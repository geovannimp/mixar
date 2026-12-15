//! Runtime StemgenRT graph unrolling and multi-hop execution.
//!
//! The pinned model is a single-hop streaming graph. Unrolling clones its
//! non-constant nodes N times in memory, chains each hop's `next_<state>`
//! outputs into the next hop's state inputs, slices the block audio input per
//! hop, and concatenates the separated outputs along time. Weights,
//! initializers, opset, and IR version are preserved, and no derived artifact
//! is stored on disk.

use std::collections::{HashMap, HashSet};
use std::path::Path;

use anyhow::{anyhow, bail, Context, Result};
use onnx_protobuf::Message;
use onnx_protobuf::{
    attribute_proto::AttributeType, tensor_proto::DataType, tensor_shape_proto, AttributeProto,
    ModelProto, NodeProto, TensorProto, ValueInfoProto,
};
use ort::session::builder::GraphOptimizationLevel;
use ort::session::Session;
use ort::value::ValueType;
use protobuf::{EnumOrUnknown, MessageField};
use tracing::{info, warn};

use crate::stemgen::{
    collect_states, intra_threads_for, run_pass, State, HOP, STEMGEN_AUDIO_INPUT,
    STEMGEN_STATE_OUTPUT_PREFIX, STEMS,
};

/// Default hops per StemgenRT block.
pub const DEFAULT_STEMGEN_BLOCK_HOPS: usize = 8;
/// Largest supported block size for runtime unrolling.
pub const MAX_STEMGEN_BLOCK_HOPS: usize = 64;
/// Reject malformed graphs whose unrolled node count would be impractical.
const MAX_UNROLLED_NODES: usize = 1_000_000;

const SEPARATED_OUTPUT: &str = "separated_chunk";

fn validate_block_hops(hops_per_block: usize) -> Result<()> {
    if !(1..=MAX_STEMGEN_BLOCK_HOPS).contains(&hops_per_block) {
        bail!("StemgenRT block hops must be in 1..={MAX_STEMGEN_BLOCK_HOPS}, got {hops_per_block}");
    }
    Ok(())
}

fn int64_scalar(name: String, value: i64) -> TensorProto {
    let mut tensor = TensorProto::new();
    tensor.name = name;
    tensor.data_type = DataType::INT64 as i32;
    tensor.dims = vec![1];
    tensor.int64_data = vec![value];
    tensor
}

fn set_tensor_dims(info: &mut ValueInfoProto, dims: &[i64]) -> Result<()> {
    if !info.type_.has_tensor_type() {
        bail!("StemgenRT tensor '{}' is not a tensor", info.name);
    }
    let tensor = info.type_.mut_or_insert_default().mut_tensor_type();
    let shape = tensor.shape.mut_or_insert_default();
    shape.dim = dims
        .iter()
        .map(|dim| {
            let mut value = tensor_shape_proto::Dimension::new();
            value.set_dim_value(*dim);
            value
        })
        .collect();
    Ok(())
}

fn int_attribute(name: &str, value: i64) -> AttributeProto {
    let mut attr = AttributeProto::new();
    attr.name = name.to_owned();
    attr.type_ = EnumOrUnknown::new(AttributeType::INT);
    attr.i = value;
    attr
}

fn node(op_type: &str, name: String, inputs: Vec<String>, outputs: Vec<String>) -> NodeProto {
    let mut node = NodeProto::new();
    node.op_type = op_type.to_owned();
    node.name = name;
    node.input = inputs;
    node.output = outputs;
    node
}

/// Build an N-hop StemgenRT graph in memory from the single-hop ONNX bytes.
///
/// `hops_per_block == 1` returns the original bytes after validating the base
/// graph interface.
pub fn unroll_stemgen_model(model_bytes: &[u8], hops_per_block: usize) -> Result<Vec<u8>> {
    validate_block_hops(hops_per_block)?;
    let mut model =
        ModelProto::parse_from_bytes(model_bytes).context("parse StemgenRT ONNX model")?;
    let mut graph = model
        .graph
        .take()
        .ok_or_else(|| anyhow!("StemgenRT ONNX model has no graph"))?;

    let audio_input = graph
        .input
        .iter()
        .find(|input| input.name == STEMGEN_AUDIO_INPUT)
        .cloned()
        .ok_or_else(|| anyhow!("StemgenRT ONNX is missing '{STEMGEN_AUDIO_INPUT}' input"))?;
    let state_inputs: Vec<ValueInfoProto> = graph
        .input
        .iter()
        .filter(|input| input.name != STEMGEN_AUDIO_INPUT)
        .cloned()
        .collect();
    if state_inputs.is_empty() {
        bail!("StemgenRT ONNX has no recurrent state inputs");
    }
    let separated_output = graph
        .output
        .iter()
        .find(|output| output.name == SEPARATED_OUTPUT)
        .cloned()
        .ok_or_else(|| anyhow!("StemgenRT ONNX is missing '{SEPARATED_OUTPUT}' output"))?;

    let mut state_next: HashMap<String, String> = HashMap::with_capacity(state_inputs.len());
    for state in &state_inputs {
        let next = format!("{STEMGEN_STATE_OUTPUT_PREFIX}{}", state.name);
        if !graph.output.iter().any(|output| output.name == next) {
            bail!("StemgenRT ONNX is missing state output '{next}'");
        }
        state_next.insert(state.name.clone(), next);
    }

    if hops_per_block == 1 {
        return Ok(model_bytes.to_vec());
    }

    let constant_outputs: HashSet<String> = graph
        .node
        .iter()
        .filter(|node| node.op_type == "Constant")
        .flat_map(|node| node.output.iter().filter(|name| !name.is_empty()).cloned())
        .collect();
    let mut initializer_names: HashSet<String> = graph
        .initializer
        .iter()
        .map(|tensor| tensor.name.clone())
        .collect();
    for name in constant_outputs.iter().chain(initializer_names.iter()) {
        if name.is_empty() {
            bail!("StemgenRT ONNX has an unnamed shared tensor");
        }
    }

    let block_frames = HOP * hops_per_block;
    let non_constant_nodes = graph
        .node
        .iter()
        .filter(|node| node.op_type != "Constant")
        .count();
    let constant_nodes = graph.node.len() - non_constant_nodes;
    let capacity = non_constant_nodes
        .checked_mul(hops_per_block)
        .and_then(|count| count.checked_add(constant_nodes))
        .and_then(|count| count.checked_add(hops_per_block))
        .and_then(|count| count.checked_add(state_inputs.len()))
        .and_then(|count| count.checked_add(1))
        .ok_or_else(|| anyhow!("StemgenRT unrolled graph node count overflow"))?;
    if capacity > MAX_UNROLLED_NODES {
        bail!("StemgenRT unrolled graph would contain {capacity} nodes (max {MAX_UNROLLED_NODES})");
    }
    let mut nodes = Vec::with_capacity(capacity);
    let mut initializers = graph.initializer.clone();

    // Constants are shared across all hops.
    for node in &graph.node {
        if node.op_type == "Constant" {
            nodes.push(node.clone());
        }
    }

    for hop in 0..hops_per_block {
        let start_name = format!("slice_start_{hop}");
        let end_name = format!("slice_end_{hop}");
        let axis_name = format!("slice_axis_{hop}");
        for name in [&start_name, &end_name, &axis_name] {
            if !initializer_names.insert(name.clone()) {
                bail!("StemgenRT ONNX already defines initializer '{name}'");
            }
        }
        initializers.push(int64_scalar(start_name.clone(), (hop * HOP) as i64));
        initializers.push(int64_scalar(end_name.clone(), ((hop + 1) * HOP) as i64));
        initializers.push(int64_scalar(axis_name.clone(), 2));
        nodes.push(node(
            "Slice",
            format!("slice_{hop}"),
            vec![
                STEMGEN_AUDIO_INPUT.to_owned(),
                start_name,
                end_name,
                axis_name,
            ],
            vec![format!("{hop}/{STEMGEN_AUDIO_INPUT}")],
        ));
    }

    for hop in 0..hops_per_block {
        for source in &graph.node {
            if source.op_type == "Constant" {
                continue;
            }
            let mut cloned = source.clone();
            cloned.name = if source.name.is_empty() {
                format!("{hop}/{}_{}", source.op_type, nodes.len())
            } else {
                format!("{hop}/{}", source.name)
            };
            cloned.input = source
                .input
                .iter()
                .map(|name| {
                    if name.is_empty() {
                        return String::new();
                    }
                    if name == STEMGEN_AUDIO_INPUT {
                        return format!("{hop}/{STEMGEN_AUDIO_INPUT}");
                    }
                    if let Some(next) = state_next.get(name) {
                        return if hop == 0 {
                            name.clone()
                        } else {
                            format!("{}/{next}", hop - 1)
                        };
                    }
                    if constant_outputs.contains(name) || initializer_names.contains(name) {
                        return name.clone();
                    }
                    format!("{hop}/{name}")
                })
                .collect();
            cloned.output = source
                .output
                .iter()
                .map(|name| {
                    if name.is_empty() {
                        String::new()
                    } else {
                        format!("{hop}/{name}")
                    }
                })
                .collect();
            nodes.push(cloned);
        }
    }

    let concat_inputs: Vec<String> = (0..hops_per_block)
        .map(|hop| format!("{hop}/{SEPARATED_OUTPUT}"))
        .collect();
    let mut concat = node(
        "Concat",
        "concat_sep".to_owned(),
        concat_inputs,
        vec![SEPARATED_OUTPUT.to_owned()],
    );
    concat.attribute.push(int_attribute("axis", 3));
    nodes.push(concat);
    for state in &state_inputs {
        let next = state_next.get(&state.name).expect("validated state output");
        nodes.push(node(
            "Identity",
            format!("out_{}", state.name),
            vec![format!("{}/{next}", hops_per_block - 1)],
            vec![next.clone()],
        ));
    }

    let mut new_inputs = Vec::with_capacity(state_inputs.len() + 1);
    let mut new_audio = audio_input;
    set_tensor_dims(&mut new_audio, &[1, 2, block_frames as i64])?;
    new_inputs.push(new_audio);
    new_inputs.extend(state_inputs.iter().cloned());
    let mut new_outputs = Vec::with_capacity(state_inputs.len() + 1);
    let mut new_separated = separated_output;
    set_tensor_dims(
        &mut new_separated,
        &[1, STEMS as i64, 2, block_frames as i64],
    )?;
    new_outputs.push(new_separated);
    for state in &state_inputs {
        let next = state_next.get(&state.name).expect("validated state output");
        let info = graph
            .output
            .iter()
            .find(|output| output.name == *next)
            .cloned()
            .expect("validated state output");
        new_outputs.push(info);
    }

    graph.node = nodes;
    graph.initializer = initializers;
    graph.input = new_inputs;
    graph.output = new_outputs;
    graph.value_info.clear();
    graph.quantization_annotation.clear();
    graph.name = format!("stemgen_unrolled_{hops_per_block}");
    model.graph = MessageField::some(graph);
    model
        .write_to_bytes()
        .context("serialize unrolled StemgenRT ONNX model")
}

/// A loaded N-hop StemgenRT session plus its carried recurrent states.
pub struct MultiHopSession {
    session: Session,
    states: Vec<State>,
    hops_per_block: usize,
}

fn declared_dims(shape: &[i64]) -> Vec<i64> {
    shape.to_vec()
}

fn check_declared_shape(actual: &[i64], expected: &[i64], label: &str) -> Result<()> {
    if actual.len() != expected.len() {
        bail!("unexpected StemgenRT {label} rank: got {actual:?}, expected {expected:?}");
    }
    for (index, (actual, expected)) in actual.iter().zip(expected).enumerate() {
        if *actual > 0 && actual != expected {
            bail!(
                "unexpected StemgenRT {label} shape {actual:?} at axis {index}: expected {expected:?}"
            );
        }
    }
    Ok(())
}

impl MultiHopSession {
    /// Adopt an unrolled session, validating its block I/O shapes.
    pub fn new(session: Session, hops_per_block: usize) -> Result<Self> {
        validate_block_hops(hops_per_block)?;
        let frames = HOP * hops_per_block;
        let mut found_audio = false;
        for input in session.inputs() {
            if input.name() != STEMGEN_AUDIO_INPUT {
                continue;
            }
            found_audio = true;
            let ValueType::Tensor { shape, .. } = input.dtype() else {
                bail!("StemgenRT input '{STEMGEN_AUDIO_INPUT}' is not a tensor");
            };
            check_declared_shape(
                &declared_dims(shape),
                &[1, 2, frames as i64],
                STEMGEN_AUDIO_INPUT,
            )?;
        }
        if !found_audio {
            bail!("StemgenRT ONNX is missing '{STEMGEN_AUDIO_INPUT}' input");
        }
        let mut found_separated = false;
        for output in session.outputs() {
            if output.name() != SEPARATED_OUTPUT {
                continue;
            }
            found_separated = true;
            let ValueType::Tensor { shape, .. } = output.dtype() else {
                bail!("StemgenRT output '{SEPARATED_OUTPUT}' is not a tensor");
            };
            check_declared_shape(
                &declared_dims(shape),
                &[1, STEMS as i64, 2, frames as i64],
                SEPARATED_OUTPUT,
            )?;
        }
        if !found_separated {
            bail!("StemgenRT ONNX is missing '{SEPARATED_OUTPUT}' output");
        }
        let states = collect_states(&session)?;
        Ok(Self {
            session,
            states,
            hops_per_block,
        })
    }

    /// Hops executed by one `run_block` call.
    pub fn block_hops(&self) -> usize {
        self.hops_per_block
    }

    /// Run one N-hop block of planar `[1, 2, N*128]` audio.
    pub fn run_block(&mut self, audio: &[f32]) -> Result<[Vec<f32>; STEMS]> {
        let frames = self.hops_per_block * HOP;
        run_pass(&mut self.session, &mut self.states, audio, frames, None)
    }

    /// Run one block and accumulate its stage timings into `profile`.
    pub fn run_block_profiled(
        &mut self,
        audio: &[f32],
        profile: &mut crate::stemgen::HopProfile,
    ) -> Result<[Vec<f32>; STEMS]> {
        let frames = self.hops_per_block * HOP;
        run_pass(
            &mut self.session,
            &mut self.states,
            audio,
            frames,
            Some(profile),
        )
    }

    /// Clear the carried recurrent state (seek / re-epoch).
    pub fn reset(&mut self) {
        for state in self.states.iter_mut() {
            state.data.fill(0.0);
        }
    }

    #[cfg(test)]
    pub(crate) fn states(&self) -> &[State] {
        &self.states
    }
}

fn commit_multi_session(
    model_bytes: &[u8],
    hops_per_block: usize,
    label: &'static str,
    ep: ort::ep::ExecutionProviderDispatch,
) -> Result<MultiHopSession> {
    let intra_threads = intra_threads_for(label, None)?;
    let builder = Session::builder(crate::session::environment()?)
        .context("StemgenRT ort Session::builder")?
        .with_optimization_level(GraphOptimizationLevel::Level3)
        .map_err(|e| anyhow!("StemgenRT ort optimization level: {e}"))?
        .with_intra_threads(intra_threads)
        .map_err(|e| anyhow!("StemgenRT ort intra threads: {e}"))?;
    let session = builder
        .with_inter_threads(1)
        .map_err(|e| anyhow!("StemgenRT ort inter threads: {e}"))?
        .with_execution_providers([ep])
        .map_err(|e| anyhow!("StemgenRT ort register EP '{label}': {e}"))?
        .commit_from_memory(model_bytes)
        .context("load unrolled StemgenRT ONNX")?;
    let session = MultiHopSession::new(session, hops_per_block)?;
    info!(
        ep = label,
        block_hops = hops_per_block,
        states = session.states.len(),
        "StemgenRT live: multi-hop session ready"
    );
    Ok(session)
}

/// Load the production multi-hop StemgenRT session for `weights` (never
/// writes a derived model to disk; the unrolled graph stays in memory).
pub(crate) fn load_multi_session(
    weights: &Path,
    hops_per_block: usize,
) -> Result<(MultiHopSession, &'static str)> {
    crate::session::environment()?;
    let model_bytes = std::fs::read(weights)
        .with_context(|| format!("read StemgenRT ONNX {}", weights.display()))?;
    let unrolled = unroll_stemgen_model(&model_bytes, hops_per_block)?;
    let mut last_err = None;
    for (label, ep) in crate::ep::preferred_live_ep_cascade() {
        match commit_multi_session(&unrolled, hops_per_block, label, ep) {
            Ok(session) => return Ok((session, label)),
            Err(err) => {
                warn!(
                    ep = label,
                    error = %format!("{err:#}"),
                    "StemgenRT live: EP session failed; trying next"
                );
                last_err = Some(err);
            }
        }
    }
    Err(last_err.unwrap_or_else(|| anyhow!("no ORT execution provider could load StemgenRT")))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::stemgen::HOP;
    use onnx_protobuf::{
        type_proto, GraphProto, OperatorSetIdProto, TensorShapeProto, TypeProto, ValueInfoProto,
    };
    use std::path::PathBuf;

    fn float_value_info(name: &str, dims: &[i64]) -> ValueInfoProto {
        let mut tensor = type_proto::Tensor::new();
        tensor.elem_type = DataType::FLOAT as i32;
        let mut shape = TensorShapeProto::new();
        shape.dim = dims
            .iter()
            .map(|dim| {
                let mut value = tensor_shape_proto::Dimension::new();
                value.set_dim_value(*dim);
                value
            })
            .collect();
        tensor.shape = MessageField::some(shape);
        let mut ty = TypeProto::new();
        ty.set_tensor_type(tensor);
        let mut info = ValueInfoProto::new();
        info.name = name.to_owned();
        info.type_ = MessageField::some(ty);
        info
    }

    fn synthetic_model() -> Vec<u8> {
        let mut graph = GraphProto::new();
        graph.name = "synthetic".into();
        graph.input = vec![
            float_value_info(STEMGEN_AUDIO_INPUT, &[1, 2, HOP as i64]),
            float_value_info("state_a", &[1, 1]),
        ];
        graph.output = vec![
            float_value_info("separated_chunk", &[1, 4, 2, HOP as i64]),
            float_value_info("next_state_a", &[1, 1]),
        ];
        let mut weight = TensorProto::new();
        weight.name = "shared_weight".into();
        weight.data_type = DataType::FLOAT as i32;
        weight.dims = vec![1];
        weight.float_data = vec![1.0];
        graph.initializer.push(weight);
        let mut constant = NodeProto::new();
        constant.op_type = "Constant".into();
        constant.name = "const".into();
        constant.output = vec!["const_out".into()];
        graph.node.push(constant);
        let mut body = NodeProto::new();
        body.op_type = "Relu".into();
        body.name = "body".into();
        body.input = vec![
            STEMGEN_AUDIO_INPUT.into(),
            "state_a".into(),
            "const_out".into(),
            "shared_weight".into(),
        ];
        body.output = vec!["separated_chunk".into(), "next_state_a".into()];
        graph.node.push(body);
        let mut model = ModelProto::new();
        model.ir_version = 8;
        model.opset_import.push(OperatorSetIdProto {
            domain: String::new(),
            version: 13,
            special_fields: Default::default(),
        });
        model.graph = MessageField::some(graph);
        model.write_to_bytes().expect("synthetic model bytes")
    }

    #[test]
    fn unroll_validates_hop_range_and_malformed_models() {
        for hops in [0, MAX_STEMGEN_BLOCK_HOPS + 1, usize::MAX] {
            let error = unroll_stemgen_model(&synthetic_model(), hops)
                .expect_err("out-of-range hops rejected")
                .to_string();
            assert!(error.contains("1..=64"), "{error}");
        }
        let empty = unroll_stemgen_model(&[], 1)
            .expect_err("empty model rejected")
            .to_string();
        assert!(empty.contains("no graph"), "{empty}");
        let mut missing = synthetic_model();
        missing.truncate(missing.len() / 2);
        assert!(unroll_stemgen_model(&missing, 2).is_err());
        assert!(unroll_stemgen_model(&[0xff, 0xff, 0xff], 2).is_err());
    }

    #[test]
    fn unroll_one_hop_preserves_original_bytes() {
        let bytes = synthetic_model();
        assert_eq!(unroll_stemgen_model(&bytes, 1).expect("one hop"), bytes);
    }

    #[test]
    fn unroll_two_hops_clones_body_and_chains_state() {
        let bytes = synthetic_model();
        let unrolled = unroll_stemgen_model(&bytes, 2).expect("unroll two hops");
        let model = ModelProto::parse_from_bytes(&unrolled).expect("parse unrolled");
        let graph = model.graph.as_ref().expect("graph");
        let ops: Vec<&str> = graph
            .node
            .iter()
            .map(|node| node.op_type.as_str())
            .collect();
        assert_eq!(
            ops,
            vec!["Constant", "Slice", "Slice", "Relu", "Relu", "Concat", "Identity"],
            "unexpected unrolled node sequence"
        );
        // Shared constant once, plus three scalar int64 initializers per hop.
        assert_eq!(
            graph
                .initializer
                .iter()
                .filter(|tensor| tensor.name.starts_with("slice_"))
                .count(),
            6
        );
        let relu_inputs: Vec<&[String]> = graph
            .node
            .iter()
            .filter(|node| node.op_type == "Relu")
            .map(|node| node.input.as_slice())
            .collect();
        assert_eq!(
            relu_inputs[0],
            &[
                "0/audio_chunk".to_owned(),
                "state_a".to_owned(),
                "const_out".to_owned(),
                "shared_weight".to_owned()
            ]
        );
        assert_eq!(
            relu_inputs[1],
            &[
                "1/audio_chunk".to_owned(),
                "0/next_state_a".to_owned(),
                "const_out".to_owned(),
                "shared_weight".to_owned()
            ]
        );
        assert_eq!(
            graph
                .initializer
                .iter()
                .filter(|tensor| tensor.name == "shared_weight")
                .count(),
            1,
            "initializer must be shared, not cloned per hop"
        );
        assert_eq!(
            graph
                .node
                .iter()
                .filter(|node| node.op_type == "Constant")
                .count(),
            1,
            "constant node must be shared, not cloned per hop"
        );
        assert_eq!(graph.input[0].name, STEMGEN_AUDIO_INPUT);
        assert_eq!(graph.output[0].name, "separated_chunk");
        let concat = graph
            .node
            .iter()
            .find(|node| node.op_type == "Concat")
            .expect("concat");
        assert_eq!(concat.input, vec!["0/separated_chunk", "1/separated_chunk"]);
        let identity = graph
            .node
            .iter()
            .find(|node| node.op_type == "Identity")
            .expect("identity");
        assert_eq!(identity.input, vec!["1/next_state_a"]);
        assert_eq!(identity.output, vec!["next_state_a"]);
    }

    #[test]
    fn unroll_rejects_missing_interface_tensors() {
        let mut model = ModelProto::parse_from_bytes(&synthetic_model()).expect("parse synthetic");
        model
            .graph
            .as_mut()
            .expect("graph")
            .output
            .retain(|output| output.name != "next_state_a");
        let bytes = model.write_to_bytes().expect("bytes");
        let error = unroll_stemgen_model(&bytes, 2)
            .expect_err("missing next output rejected")
            .to_string();
        assert!(error.contains("next_state_a"), "{error}");
    }

    fn block_audio(block: usize, block_frames: usize) -> Vec<f32> {
        let mut audio = vec![0.0f32; 2 * block_frames];
        for frame in 0..block_frames {
            let sample = (block * block_frames + frame) as f32;
            audio[frame] = (sample * 0.011).sin() * 0.6 + (block as f32 * 0.13).tanh();
            audio[block_frames + frame] = (sample * 0.019).cos() * 0.4;
        }
        audio
    }

    fn hop_audio(block: &[f32], block_frames: usize, hop: usize) -> Vec<f32> {
        let mut audio = vec![0.0f32; 2 * HOP];
        let start = hop * HOP;
        audio[..HOP].copy_from_slice(&block[start..start + HOP]);
        audio[HOP..].copy_from_slice(&block[block_frames + start..block_frames + start + HOP]);
        audio
    }

    fn assert_state_parity(multi: &MultiHopSession, seq: &crate::stemgen::LiveHopSession) {
        let multi_states = multi.states();
        let seq_states = seq.states();
        assert_eq!(multi_states.len(), seq_states.len());
        for (multi_state, seq_state) in multi_states.iter().zip(seq_states) {
            assert_eq!(multi_state.name, seq_state.name);
            assert_eq!(multi_state.data.len(), seq_state.data.len());
            for (index, (actual, expected)) in multi_state
                .data
                .iter()
                .zip(seq_state.data.iter())
                .enumerate()
            {
                assert!(
                    (actual - expected).abs() <= 1e-6,
                    "state {} sample {index}: multi {actual} vs seq {expected}",
                    multi_state.name
                );
            }
        }
    }

    #[test]
    #[ignore = "requires MIXAR_STEMGEN_MODEL pointing at stemgenrt ONNX"]
    fn multi_hop_parity_matches_sequential_single_hop_through_reset() {
        let Some(model) = std::env::var_os("MIXAR_STEMGEN_MODEL").map(PathBuf::from) else {
            return;
        };
        const BLOCK_HOPS: usize = 8;
        let block_frames = BLOCK_HOPS * HOP;
        let (mut multi, _) = load_multi_session(&model, BLOCK_HOPS).expect("multi-hop session");
        let (mut seq, _) = crate::stemgen::load_session(&model).expect("single-hop session");
        assert_eq!(multi.block_hops(), BLOCK_HOPS);

        let verify_block = |block_index: usize,
                            multi: &mut MultiHopSession,
                            seq: &mut crate::stemgen::LiveHopSession| {
            let audio = block_audio(block_index, block_frames);
            let multi_out = multi.run_block(&audio).expect("multi block");
            for hop in 0..BLOCK_HOPS {
                let hop_out = seq
                    .run(&hop_audio(&audio, block_frames, hop))
                    .expect("seq hop");
                for stem in 0..STEMS {
                    for frame in 0..HOP {
                        for channel in 0..2 {
                            let block_frame = hop * HOP + frame;
                            let actual = multi_out[stem][block_frame * 2 + channel];
                            let expected = hop_out[stem][frame * 2 + channel];
                            assert!(
                                (actual - expected).abs() <= 1e-6,
                                "block {block_index} hop {hop} stem {stem} frame {frame} ch {channel}: {actual} vs {expected}"
                            );
                        }
                    }
                }
            }
            assert_state_parity(multi, seq);
        };

        for block in 0..3 {
            verify_block(block, &mut multi, &mut seq);
        }

        multi.reset();
        seq.reset();
        for block in 3..5 {
            verify_block(block, &mut multi, &mut seq);
        }
    }
}
