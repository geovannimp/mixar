//! Runtime StemgenRT graph unrolling and multi-hop execution.
//!
//! The pinned model is a single-hop streaming graph. Unrolling clones its
//! non-constant nodes N times in memory, chains each hop's `next_<state>`
//! outputs into the next hop's state inputs, slices the block audio input per
//! hop, and concatenates the separated outputs along time. Weights,
//! initializers, opset, and IR version are preserved, and no derived artifact
//! is stored on disk.
//!
//! The ONNX transform is implemented directly on the protobuf wire format so
//! the crate does not depend on `onnx-protobuf` / `protobuf` (protobuf 3.4.0
//! is affected by RUSTSEC-2024-0437). Unknown fields are preserved verbatim.

use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};

use anyhow::{anyhow, bail, Context, Result};
use ort::session::builder::GraphOptimizationLevel;
use ort::session::Session;
use ort::value::{TensorElementType, ValueType};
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
const FLOAT_ELEM_TYPE: u64 = 1;
const INT64_ELEM_TYPE: u64 = 7;
const ATTRIBUTE_TYPE_INT: u64 = 2;

fn validate_block_hops(hops_per_block: usize) -> Result<()> {
    if !(1..=MAX_STEMGEN_BLOCK_HOPS).contains(&hops_per_block) {
        bail!("StemgenRT block hops must be in 1..={MAX_STEMGEN_BLOCK_HOPS}, got {hops_per_block}");
    }
    Ok(())
}

fn check_stop(stop: Option<&AtomicBool>) -> Result<()> {
    if stop.is_some_and(|flag| flag.load(Ordering::Acquire)) {
        bail!("StemgenRT graph build cancelled");
    }
    Ok(())
}

// ---------------------------------------------------------------------------
// Minimal protobuf wire codec
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug)]
struct Field<'a> {
    number: u32,
    wire: u8,
    raw: &'a [u8],
    value: FieldValue<'a>,
}

#[derive(Clone, Copy, Debug)]
enum FieldValue<'a> {
    Varint(u64),
    Fixed,
    Bytes(&'a [u8]),
}

impl<'a> Field<'a> {
    fn varint(&self) -> Result<u64> {
        match self.value {
            FieldValue::Varint(value) => Ok(value),
            _ => bail!(
                "protobuf field {} has wire type {}, expected varint",
                self.number,
                self.wire
            ),
        }
    }

    fn bytes(&self) -> Result<&'a [u8]> {
        match self.value {
            FieldValue::Bytes(bytes) => Ok(bytes),
            _ => bail!(
                "protobuf field {} has wire type {}, expected length-delimited",
                self.number,
                self.wire
            ),
        }
    }

    fn string(&self) -> Result<&'a str> {
        std::str::from_utf8(self.bytes()?)
            .with_context(|| format!("protobuf field {} is not valid UTF-8", self.number))
    }
}

fn read_varint(bytes: &[u8], pos: &mut usize) -> Result<u64> {
    let mut result = 0u64;
    for index in 0..10 {
        let byte = *bytes
            .get(*pos)
            .ok_or_else(|| anyhow!("truncated protobuf varint"))?;
        *pos += 1;
        let value = u64::from(byte & 0x7f);
        if index == 9 && value > 1 {
            bail!("protobuf varint overflow");
        }
        result |= value << (7 * index);
        if byte & 0x80 == 0 {
            return Ok(result);
        }
    }
    bail!("protobuf varint runs past 10 bytes")
}

fn parse_fields(bytes: &[u8]) -> Result<Vec<Field<'_>>> {
    let mut fields = Vec::new();
    let mut pos = 0usize;
    while pos < bytes.len() {
        let field_start = pos;
        let tag = read_varint(bytes, &mut pos)?;
        let number = tag >> 3;
        let wire = (tag & 0x07) as u8;
        if number == 0 || number > u64::from(u32::MAX) {
            bail!("invalid protobuf field number {number}");
        }
        let value = match wire {
            0 => FieldValue::Varint(read_varint(bytes, &mut pos)?),
            1 => {
                let end = pos
                    .checked_add(8)
                    .filter(|&end| end <= bytes.len())
                    .ok_or_else(|| anyhow!("truncated protobuf 64-bit field"))?;
                pos = end;
                FieldValue::Fixed
            }
            2 => {
                let len = read_varint(bytes, &mut pos)?;
                let len = usize::try_from(len).context("protobuf length field out of range")?;
                let end = pos
                    .checked_add(len)
                    .filter(|&end| end <= bytes.len())
                    .ok_or_else(|| anyhow!("truncated protobuf length-delimited field"))?;
                let slice = &bytes[pos..end];
                pos = end;
                FieldValue::Bytes(slice)
            }
            5 => {
                let end = pos
                    .checked_add(4)
                    .filter(|&end| end <= bytes.len())
                    .ok_or_else(|| anyhow!("truncated protobuf 32-bit field"))?;
                pos = end;
                FieldValue::Fixed
            }
            other => bail!("unsupported protobuf wire type {other}"),
        };
        fields.push(Field {
            number: number as u32,
            wire,
            raw: &bytes[field_start..pos],
            value,
        });
    }
    Ok(fields)
}

fn push_varint(out: &mut Vec<u8>, mut value: u64) {
    loop {
        let byte = (value & 0x7f) as u8;
        value >>= 7;
        if value == 0 {
            out.push(byte);
            return;
        }
        out.push(byte | 0x80);
    }
}

fn push_tag(out: &mut Vec<u8>, number: u32, wire: u8) {
    push_varint(out, (u64::from(number) << 3) | u64::from(wire));
}

fn push_varint_field(out: &mut Vec<u8>, number: u32, value: u64) {
    push_tag(out, number, 0);
    push_varint(out, value);
}

fn push_bytes_field(out: &mut Vec<u8>, number: u32, bytes: &[u8]) {
    push_tag(out, number, 2);
    push_varint(out, bytes.len() as u64);
    out.extend_from_slice(bytes);
}

fn push_string_field(out: &mut Vec<u8>, number: u32, value: &str) {
    push_bytes_field(out, number, value.as_bytes());
}

// ---------------------------------------------------------------------------
// ONNX message helpers
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Eq)]
enum DimSpec {
    Value(i64),
    Dynamic,
}

#[derive(Debug, Clone)]
struct TensorInfo {
    name: String,
    elem_type: i32,
    shape: Option<Vec<DimSpec>>,
}

#[derive(Debug)]
struct ParsedNode<'a> {
    fields: Vec<Field<'a>>,
    message: &'a [u8],
    name: String,
    op_type: String,
    inputs: Vec<String>,
    outputs: Vec<String>,
}

impl<'a> ParsedNode<'a> {
    fn parse(message: &'a [u8]) -> Result<Self> {
        let fields = parse_fields(message).context("parse NodeProto")?;
        let mut name = None;
        let mut op_type = None;
        let mut inputs = Vec::new();
        let mut outputs = Vec::new();
        for field in &fields {
            match field.number {
                1 => inputs.push(field.string()?.to_owned()),
                2 => outputs.push(field.string()?.to_owned()),
                3 => {
                    let value = field.string()?.to_owned();
                    if name.replace(value).is_some() {
                        bail!("StemgenRT node has duplicate name fields");
                    }
                }
                4 => {
                    let value = field.string()?.to_owned();
                    if op_type.replace(value).is_some() {
                        bail!("StemgenRT node has duplicate op_type fields");
                    }
                }
                _ => {}
            }
        }
        let op_type = op_type.ok_or_else(|| anyhow!("StemgenRT node is missing op_type"))?;
        if op_type.is_empty() {
            bail!("StemgenRT node has an empty op_type");
        }
        Ok(Self {
            fields,
            message,
            name: name.unwrap_or_default(),
            op_type,
            inputs,
            outputs,
        })
    }
}

fn parse_dimension(bytes: &[u8]) -> Result<DimSpec> {
    let fields = parse_fields(bytes).context("parse TensorShapeProto.Dimension")?;
    let mut value = None;
    for field in &fields {
        if field.number == 1 {
            let raw = field.varint()?;
            if value.replace(raw as i64).is_some() {
                bail!("TensorShapeProto dimension has duplicate dim_value");
            }
        }
    }
    Ok(match value {
        Some(value) => DimSpec::Value(value),
        None => DimSpec::Dynamic,
    })
}

fn parse_shape(bytes: &[u8]) -> Result<Vec<DimSpec>> {
    let fields = parse_fields(bytes).context("parse TensorShapeProto")?;
    let mut dims = Vec::new();
    for field in &fields {
        if field.number == 1 {
            dims.push(parse_dimension(field.bytes()?)?);
        }
    }
    Ok(dims)
}

fn parse_tensor_info(value_info: &[u8]) -> Result<TensorInfo> {
    let fields = parse_fields(value_info).context("parse ValueInfoProto")?;
    let mut name = None;
    let mut type_bytes = None;
    for field in &fields {
        match field.number {
            1 => {
                let value = field.string()?.to_owned();
                if name.replace(value).is_some() {
                    bail!("StemgenRT ValueInfoProto has duplicate name fields");
                }
            }
            2 => {
                let bytes = field.bytes()?;
                if type_bytes.replace(bytes).is_some() {
                    bail!("StemgenRT ValueInfoProto has duplicate type fields");
                }
            }
            _ => {}
        }
    }
    let name = name.unwrap_or_default();
    let type_bytes = type_bytes.ok_or_else(|| anyhow!("StemgenRT tensor '{name}' has no type"))?;
    let type_fields = parse_fields(type_bytes).context("parse TypeProto")?;
    let mut tensor_bytes = None;
    for field in &type_fields {
        if field.number == 1 {
            let bytes = field.bytes()?;
            if tensor_bytes.replace(bytes).is_some() {
                bail!("StemgenRT tensor '{name}' has multiple tensor types");
            }
        }
    }
    let tensor_bytes =
        tensor_bytes.ok_or_else(|| anyhow!("StemgenRT tensor '{name}' is not a tensor"))?;
    let tensor_fields = parse_fields(tensor_bytes).context("parse TypeProto.Tensor")?;
    let mut elem_type = None;
    let mut shape = None;
    for field in &tensor_fields {
        match field.number {
            1 => {
                let raw = field.varint()?;
                let value = i32::try_from(raw).context("tensor elem_type out of range")?;
                if elem_type.replace(value).is_some() {
                    bail!("StemgenRT tensor '{name}' has duplicate elem_type");
                }
            }
            2 => {
                let dims = parse_shape(field.bytes()?)?;
                if shape.replace(dims).is_some() {
                    bail!("StemgenRT tensor '{name}' has duplicate shape");
                }
            }
            _ => {}
        }
    }
    let elem_type =
        elem_type.ok_or_else(|| anyhow!("StemgenRT tensor '{name}' has no elem_type"))?;
    Ok(TensorInfo {
        name,
        elem_type,
        shape,
    })
}

fn encode_shape_dims(dims: &[i64]) -> Vec<u8> {
    let mut shape = Vec::new();
    for &dim in dims {
        let mut dimension = Vec::new();
        push_varint_field(&mut dimension, 1, dim as u64);
        push_bytes_field(&mut shape, 1, &dimension);
    }
    shape
}

fn rewrite_tensor_with_dims(tensor: &[u8], dims: &[i64]) -> Result<Vec<u8>> {
    let fields = parse_fields(tensor).context("parse TensorProto type")?;
    let mut out = Vec::new();
    let mut replaced = false;
    for field in &fields {
        if field.number == 2 {
            if replaced {
                continue;
            }
            push_bytes_field(&mut out, 2, &encode_shape_dims(dims));
            replaced = true;
        } else {
            out.extend_from_slice(field.raw);
        }
    }
    if !replaced {
        push_bytes_field(&mut out, 2, &encode_shape_dims(dims));
    }
    Ok(out)
}

fn rewrite_type_with_dims(type_bytes: &[u8], dims: &[i64]) -> Result<Vec<u8>> {
    let fields = parse_fields(type_bytes).context("parse TypeProto")?;
    let mut out = Vec::new();
    let mut replaced = false;
    for field in &fields {
        if field.number == 1 {
            if replaced {
                continue;
            }
            let tensor = rewrite_tensor_with_dims(field.bytes()?, dims)?;
            push_bytes_field(&mut out, 1, &tensor);
            replaced = true;
        } else {
            out.extend_from_slice(field.raw);
        }
    }
    if !replaced {
        bail!("StemgenRT tensor type has no tensor_type to rewrite");
    }
    Ok(out)
}

fn value_info_with_dims(value_info: &[u8], dims: &[i64]) -> Result<Vec<u8>> {
    let fields = parse_fields(value_info).context("parse ValueInfoProto")?;
    let mut out = Vec::new();
    let mut replaced = false;
    for field in &fields {
        if field.number == 2 {
            if replaced {
                continue;
            }
            let new_type = rewrite_type_with_dims(field.bytes()?, dims)?;
            push_bytes_field(&mut out, 2, &new_type);
            replaced = true;
        } else {
            out.extend_from_slice(field.raw);
        }
    }
    if !replaced {
        bail!("StemgenRT ValueInfoProto has no type to rewrite");
    }
    Ok(out)
}

fn parse_tensor_name(tensor: &[u8]) -> Result<Option<String>> {
    let fields = parse_fields(tensor).context("parse TensorProto")?;
    let mut name = None;
    for field in &fields {
        if field.number == 8 {
            let value = field.string()?.to_owned();
            if name.replace(value).is_some() {
                bail!("TensorProto has duplicate name fields");
            }
        }
    }
    Ok(name)
}

fn parse_sparse_names(sparse: &[u8]) -> Result<Vec<String>> {
    let fields = parse_fields(sparse).context("parse SparseTensorProto")?;
    let mut names = Vec::new();
    for field in &fields {
        if field.number == 1 || field.number == 2 {
            let name = parse_tensor_name(field.bytes()?)?
                .ok_or_else(|| anyhow!("SparseTensorProto tensor has no name"))?;
            if name.is_empty() {
                bail!("SparseTensorProto tensor has an empty name");
            }
            names.push(name);
        }
    }
    Ok(names)
}

fn validate_float_static(info: &TensorInfo, label: &str) -> Result<Vec<i64>> {
    if info.elem_type != FLOAT_ELEM_TYPE as i32 {
        bail!(
            "StemgenRT {label} must be float (elem_type {}), got {}",
            FLOAT_ELEM_TYPE,
            info.elem_type
        );
    }
    let shape = info
        .shape
        .as_ref()
        .ok_or_else(|| anyhow!("StemgenRT {label} has no tensor shape"))?;
    let mut dims = Vec::with_capacity(shape.len());
    for (axis, dim) in shape.iter().enumerate() {
        match dim {
            DimSpec::Value(value) if *value > 0 => dims.push(*value),
            DimSpec::Value(value) => {
                bail!("StemgenRT {label} has non-positive dimension {value} at axis {axis}")
            }
            DimSpec::Dynamic => {
                bail!("StemgenRT {label} has a dynamic dimension at axis {axis}")
            }
        }
    }
    Ok(dims)
}

fn validate_float_exact(info: &TensorInfo, label: &str, expected: &[i64]) -> Result<()> {
    let dims = validate_float_static(info, label)?;
    if dims != expected {
        bail!("StemgenRT {label} shape {dims:?} must be {expected:?}");
    }
    Ok(())
}

struct ValueEntry<'a> {
    info: TensorInfo,
    field: Field<'a>,
}

struct StateEntry<'a> {
    name: String,
    dims: Vec<i64>,
    next_name: String,
    input_field: Field<'a>,
    output_field: Field<'a>,
}

struct InitEntry<'a> {
    name: String,
    field: Field<'a>,
}

struct BaseGraph<'a> {
    fields: Vec<Field<'a>>,
    nodes: Vec<ParsedNode<'a>>,
    inputs: Vec<ValueEntry<'a>>,
    audio_index: usize,
    states: Vec<StateEntry<'a>>,
    outputs: Vec<ValueEntry<'a>>,
    separated_index: usize,
    initializers: Vec<InitEntry<'a>>,
    initializer_names: Vec<String>,
    sparse_names: Vec<String>,
}

fn parse_base_graph(graph_bytes: &[u8]) -> Result<BaseGraph<'_>> {
    let fields = parse_fields(graph_bytes).context("parse GraphProto")?;
    let mut nodes = Vec::new();
    let mut inputs = Vec::new();
    let mut outputs = Vec::new();
    let mut initializers = Vec::new();
    let mut initializer_names = Vec::new();
    let mut sparse_names = Vec::new();
    let mut seen_inputs = HashSet::new();

    for field in &fields {
        match field.number {
            1 => nodes.push(ParsedNode::parse(field.bytes()?)?),
            5 => {
                let name = parse_tensor_name(field.bytes()?)?
                    .ok_or_else(|| anyhow!("StemgenRT ONNX has an unnamed shared tensor"))?;
                if name.is_empty() {
                    bail!("StemgenRT ONNX has an unnamed shared tensor");
                }
                initializers.push(InitEntry {
                    name: name.clone(),
                    field: *field,
                });
                initializer_names.push(name);
            }
            11 => {
                let info = parse_tensor_info(field.bytes()?)?;
                if info.name.is_empty() {
                    bail!("StemgenRT ONNX has an unnamed graph input");
                }
                if !seen_inputs.insert(info.name.clone()) {
                    bail!("StemgenRT ONNX has duplicate input '{}'", info.name);
                }
                inputs.push(ValueEntry {
                    info,
                    field: *field,
                });
            }
            12 => {
                let info = parse_tensor_info(field.bytes()?)?;
                if info.name.is_empty() {
                    bail!("StemgenRT ONNX has an unnamed graph output");
                }
                outputs.push(ValueEntry {
                    info,
                    field: *field,
                });
            }
            15 => sparse_names.extend(parse_sparse_names(field.bytes()?)?),
            _ => {}
        }
    }

    if nodes.is_empty() {
        bail!("StemgenRT ONNX graph has no nodes");
    }

    let audio_index = inputs
        .iter()
        .position(|input| input.info.name == STEMGEN_AUDIO_INPUT)
        .ok_or_else(|| anyhow!("StemgenRT ONNX is missing '{STEMGEN_AUDIO_INPUT}' input"))?;
    validate_float_exact(
        &inputs[audio_index].info,
        STEMGEN_AUDIO_INPUT,
        &[1, 2, HOP as i64],
    )?;

    let mut states = Vec::new();
    for input in &inputs {
        if input.info.name == STEMGEN_AUDIO_INPUT {
            continue;
        }
        let label = format!("state input '{}'", input.info.name);
        let dims = validate_float_static(&input.info, &label)?;
        let name = input.info.name.clone();
        let next_name = format!("{STEMGEN_STATE_OUTPUT_PREFIX}{name}");
        states.push(StateEntry {
            name,
            dims,
            next_name,
            input_field: input.field,
            // Placeholder; replaced when the matching output is validated.
            output_field: input.field,
        });
    }
    if states.is_empty() {
        bail!("StemgenRT ONNX has no recurrent state inputs");
    }

    let separated_index = outputs
        .iter()
        .position(|output| output.info.name == SEPARATED_OUTPUT)
        .ok_or_else(|| anyhow!("StemgenRT ONNX is missing '{SEPARATED_OUTPUT}' output"))?;
    validate_float_exact(
        &outputs[separated_index].info,
        SEPARATED_OUTPUT,
        &[1, STEMS as i64, 2, HOP as i64],
    )?;

    let mut state_output_seen = vec![false; states.len()];
    for output in &outputs {
        if output.info.name == SEPARATED_OUTPUT {
            continue;
        }
        let state_index = states
            .iter()
            .position(|state| state.next_name == output.info.name)
            .ok_or_else(|| {
                anyhow!(
                    "StemgenRT ONNX has unsupported output '{}'",
                    output.info.name
                )
            })?;
        if state_output_seen[state_index] {
            bail!(
                "StemgenRT ONNX has duplicate state output '{}'",
                output.info.name
            );
        }
        let label = format!("state output '{}'", output.info.name);
        let out_dims = validate_float_static(&output.info, &label)?;
        let state = &states[state_index];
        if out_dims != state.dims {
            bail!(
                "StemgenRT state output '{}' shape {out_dims:?} does not match input '{}' shape {:?}",
                output.info.name,
                state.name,
                state.dims
            );
        }
        state_output_seen[state_index] = true;
        states[state_index].output_field = output.field;
    }
    for (index, seen) in state_output_seen.iter().enumerate() {
        if !seen {
            bail!(
                "StemgenRT ONNX is missing state output '{}'",
                states[index].next_name
            );
        }
    }

    Ok(BaseGraph {
        fields,
        nodes,
        inputs,
        audio_index,
        states,
        outputs,
        separated_index,
        initializers,
        initializer_names,
        sparse_names,
    })
}

fn encode_node(
    op_type: &str,
    name: &str,
    inputs: &[String],
    outputs: &[String],
    attributes: &[Vec<u8>],
) -> Vec<u8> {
    let mut out = Vec::new();
    for input in inputs {
        push_string_field(&mut out, 1, input);
    }
    for output in outputs {
        push_string_field(&mut out, 2, output);
    }
    push_string_field(&mut out, 3, name);
    push_string_field(&mut out, 4, op_type);
    for attribute in attributes {
        push_bytes_field(&mut out, 5, attribute);
    }
    out
}

fn rewrite_node(
    node: &ParsedNode<'_>,
    new_name: &str,
    new_inputs: &[String],
    new_outputs: &[String],
) -> Result<Vec<u8>> {
    let mut out = Vec::new();
    let mut emitted_inputs = false;
    let mut emitted_outputs = false;
    let mut emitted_name = false;
    for field in &node.fields {
        match field.number {
            1 => {
                if !emitted_inputs {
                    for input in new_inputs {
                        push_string_field(&mut out, 1, input);
                    }
                    emitted_inputs = true;
                }
            }
            2 => {
                if !emitted_outputs {
                    for output in new_outputs {
                        push_string_field(&mut out, 2, output);
                    }
                    emitted_outputs = true;
                }
            }
            3 => {
                if !emitted_name {
                    push_string_field(&mut out, 3, new_name);
                    emitted_name = true;
                }
            }
            _ => out.extend_from_slice(field.raw),
        }
    }
    if !emitted_inputs {
        for input in new_inputs {
            push_string_field(&mut out, 1, input);
        }
    }
    if !emitted_outputs {
        for output in new_outputs {
            push_string_field(&mut out, 2, output);
        }
    }
    if !emitted_name && !new_name.is_empty() {
        push_string_field(&mut out, 3, new_name);
    }
    Ok(out)
}

fn int64_scalar_bytes(name: &str, value: i64) -> Vec<u8> {
    let mut out = Vec::new();
    push_string_field(&mut out, 8, name);
    push_varint_field(&mut out, 1, 1);
    push_varint_field(&mut out, 2, INT64_ELEM_TYPE);
    push_bytes_field(&mut out, 9, &value.to_le_bytes());
    out
}

fn int_attribute(name: &str, value: i64) -> Vec<u8> {
    let mut out = Vec::new();
    push_string_field(&mut out, 1, name);
    push_varint_field(&mut out, 3, value as u64);
    push_varint_field(&mut out, 20, ATTRIBUTE_TYPE_INT);
    out
}

fn reserve_tensor_name(used: &mut HashSet<String>, name: &str) -> Result<()> {
    if !used.insert(name.to_owned()) {
        bail!("generated StemgenRT tensor name '{name}' collides with an existing definition");
    }
    Ok(())
}

fn reserve_node_name(used: &mut HashSet<String>, name: &str) -> Result<()> {
    if !used.insert(name.to_owned()) {
        bail!("generated StemgenRT node name '{name}' collides with an existing node name");
    }
    Ok(())
}

fn find_producer<'n, 'a>(nodes: &'n [ParsedNode<'a>], name: &str) -> Result<&'n ParsedNode<'a>> {
    let mut found = None;
    for node in nodes {
        if node.outputs.iter().any(|output| output == name) {
            if found.is_some() {
                bail!("StemgenRT tensor '{name}' has multiple node producers");
            }
            found = Some(node);
        }
    }
    found.ok_or_else(|| {
        anyhow!("StemgenRT output '{name}' is not produced by a cloned graph node (unsupported)")
    })
}

enum NodeOut<'a> {
    Raw(&'a [u8]),
    Owned(Vec<u8>),
}

enum FieldOut<'a> {
    Raw(&'a [u8]),
    Owned(Vec<u8>),
}

fn emit_field_out(out: &mut Vec<u8>, number: u32, value: &FieldOut<'_>) {
    match value {
        FieldOut::Raw(bytes) => push_bytes_field(out, number, bytes),
        FieldOut::Owned(bytes) => push_bytes_field(out, number, bytes),
    }
}

fn prospective_node_count(graph: &BaseGraph<'_>, hops: usize) -> Result<usize> {
    let non_constant_nodes = graph
        .nodes
        .iter()
        .filter(|node| node.op_type != "Constant")
        .count();
    let constant_nodes = graph.nodes.len() - non_constant_nodes;
    non_constant_nodes
        .checked_mul(hops)
        .and_then(|count| count.checked_add(constant_nodes))
        .and_then(|count| count.checked_add(hops))
        .and_then(|count| count.checked_add(graph.states.len()))
        .and_then(|count| count.checked_add(1))
        .ok_or_else(|| anyhow!("StemgenRT unrolled graph node count overflow"))
}

fn transform_graph(
    graph: &BaseGraph<'_>,
    hops_per_block: usize,
    stop: Option<&AtomicBool>,
) -> Result<Vec<u8>> {
    let capacity = prospective_node_count(graph, hops_per_block)?;
    if capacity > MAX_UNROLLED_NODES {
        bail!("StemgenRT unrolled graph would contain {capacity} nodes (max {MAX_UNROLLED_NODES})");
    }

    let mut constant_outputs = HashSet::new();
    for node in graph.nodes.iter().filter(|node| node.op_type == "Constant") {
        if node.outputs.is_empty() {
            bail!("StemgenRT Constant node has no output");
        }
        for output in &node.outputs {
            if output.is_empty() {
                bail!("StemgenRT ONNX has an unnamed shared tensor");
            }
            if !constant_outputs.insert(output.clone()) {
                bail!("StemgenRT ONNX has duplicate Constant output '{output}'");
            }
        }
    }

    let mut reserved_tensors = HashSet::new();
    for input in &graph.inputs {
        reserved_tensors.insert(input.info.name.clone());
    }
    for output in &graph.outputs {
        reserved_tensors.insert(output.info.name.clone());
    }
    for node in &graph.nodes {
        for output in &node.outputs {
            if !output.is_empty() {
                reserved_tensors.insert(output.clone());
            }
        }
    }
    for init in &graph.initializers {
        reserved_tensors.insert(init.name.clone());
    }
    for name in &graph.sparse_names {
        reserved_tensors.insert(name.clone());
    }

    let mut used_node_names = HashSet::new();
    for node in &graph.nodes {
        if !node.name.is_empty() {
            used_node_names.insert(node.name.clone());
        }
    }

    let mut shared_names: HashSet<String> = constant_outputs.iter().cloned().collect();
    shared_names.extend(graph.initializer_names.iter().cloned());
    shared_names.extend(graph.sparse_names.iter().cloned());

    let state_next: HashMap<String, String> = graph
        .states
        .iter()
        .map(|state| (state.name.clone(), state.next_name.clone()))
        .collect();

    // Resolve state feedback edges against the actual producer of each
    // `next_<state>` output; a shared Constant or non-node supplier cannot be
    // cloned per hop and would otherwise leave a dangling reference.
    for state in &graph.states {
        let next = &state.next_name;
        if constant_outputs.contains(next) {
            bail!("StemgenRT state output '{next}' is supplied by a shared Constant (unsupported)");
        }
        if graph.initializer_names.iter().any(|name| name == next)
            || graph.sparse_names.iter().any(|name| name == next)
            || graph.inputs.iter().any(|input| input.info.name == *next)
        {
            bail!("StemgenRT state output '{next}' is supplied by a shared tensor (unsupported)");
        }
        let producer = find_producer(&graph.nodes, next)?;
        if producer.op_type == "Constant" {
            bail!("StemgenRT state output '{next}' is supplied by a shared Constant (unsupported)");
        }
    }
    if constant_outputs.contains(SEPARATED_OUTPUT) {
        bail!(
            "StemgenRT output '{SEPARATED_OUTPUT}' is supplied by a shared Constant (unsupported)"
        );
    }
    let separated_producer = find_producer(&graph.nodes, SEPARATED_OUTPUT)?;
    if separated_producer.op_type == "Constant" {
        bail!(
            "StemgenRT output '{SEPARATED_OUTPUT}' is supplied by a shared Constant (unsupported)"
        );
    }

    let scaled_frames = HOP * hops_per_block;
    let mut nodes_out: Vec<NodeOut<'_>> = Vec::with_capacity(capacity);
    for node in &graph.nodes {
        if node.op_type == "Constant" {
            nodes_out.push(NodeOut::Raw(node.message));
        }
    }

    let mut initializers_out: Vec<FieldOut<'_>> =
        Vec::with_capacity(graph.initializers.len() + hops_per_block.saturating_mul(3));
    for init in &graph.initializers {
        initializers_out.push(FieldOut::Raw(init.field.bytes()?));
    }

    for hop in 0..hops_per_block {
        check_stop(stop)?;
        let start_name = format!("slice_start_{hop}");
        let end_name = format!("slice_end_{hop}");
        let axis_name = format!("slice_axis_{hop}");
        let slice_start = ((hop * HOP) as i64).to_string();
        let slice_end = (((hop + 1) * HOP) as i64).to_string();
        let slice_axis = 2i64.to_string();
        for (name, value) in [
            (&start_name, slice_start.as_str()),
            (&end_name, slice_end.as_str()),
            (&axis_name, slice_axis.as_str()),
        ] {
            reserve_tensor_name(&mut reserved_tensors, name)?;
            shared_names.insert(name.clone());
            let value: i64 = value.parse().expect("prepared int64 literal");
            initializers_out.push(FieldOut::Owned(int64_scalar_bytes(name, value)));
        }
        let slice_node_name = format!("slice_{hop}");
        reserve_node_name(&mut used_node_names, &slice_node_name)?;
        let slice_output = format!("{hop}/{STEMGEN_AUDIO_INPUT}");
        reserve_tensor_name(&mut reserved_tensors, &slice_output)?;
        nodes_out.push(NodeOut::Owned(encode_node(
            "Slice",
            &slice_node_name,
            &[
                STEMGEN_AUDIO_INPUT.to_owned(),
                start_name,
                end_name,
                axis_name,
            ],
            std::slice::from_ref(&slice_output),
            &[],
        )));
    }

    for hop in 0..hops_per_block {
        check_stop(stop)?;
        for source in &graph.nodes {
            if source.op_type == "Constant" {
                continue;
            }
            let node_name = if source.name.is_empty() {
                format!("{hop}/{}_{}", source.op_type, nodes_out.len())
            } else {
                format!("{hop}/{}", source.name)
            };
            reserve_node_name(&mut used_node_names, &node_name)?;
            let mut new_inputs = Vec::with_capacity(source.inputs.len());
            for input in &source.inputs {
                let mapped = if input.is_empty() {
                    String::new()
                } else if input == STEMGEN_AUDIO_INPUT {
                    format!("{hop}/{STEMGEN_AUDIO_INPUT}")
                } else if let Some(next) = state_next.get(input) {
                    if hop == 0 {
                        input.clone()
                    } else {
                        format!("{}/{next}", hop - 1)
                    }
                } else if shared_names.contains(input) {
                    input.clone()
                } else {
                    format!("{hop}/{input}")
                };
                new_inputs.push(mapped);
            }
            let mut new_outputs = Vec::with_capacity(source.outputs.len());
            for output in &source.outputs {
                if output.is_empty() {
                    new_outputs.push(String::new());
                } else {
                    let mapped = format!("{hop}/{output}");
                    reserve_tensor_name(&mut reserved_tensors, &mapped)?;
                    new_outputs.push(mapped);
                }
            }
            let cloned = rewrite_node(source, &node_name, &new_inputs, &new_outputs)?;
            nodes_out.push(NodeOut::Owned(cloned));
        }
    }

    reserve_node_name(&mut used_node_names, "concat_sep")?;
    let concat_inputs: Vec<String> = (0..hops_per_block)
        .map(|hop| format!("{hop}/{SEPARATED_OUTPUT}"))
        .collect();
    nodes_out.push(NodeOut::Owned(encode_node(
        "Concat",
        "concat_sep",
        &concat_inputs,
        &[SEPARATED_OUTPUT.to_owned()],
        &[int_attribute("axis", 3)],
    )));

    for state in &graph.states {
        let identity_name = format!("out_{}", state.name);
        reserve_node_name(&mut used_node_names, &identity_name)?;
        nodes_out.push(NodeOut::Owned(encode_node(
            "Identity",
            &identity_name,
            &[format!("{}/{}", hops_per_block - 1, state.next_name)],
            std::slice::from_ref(&state.next_name),
            &[],
        )));
    }

    let audio_info = value_info_with_dims(
        graph.inputs[graph.audio_index].field.bytes()?,
        &[1, 2, scaled_frames as i64],
    )?;
    let mut inputs_out: Vec<FieldOut<'_>> = Vec::with_capacity(graph.states.len() + 1);
    inputs_out.push(FieldOut::Owned(audio_info));
    for state in &graph.states {
        inputs_out.push(FieldOut::Raw(state.input_field.bytes()?));
    }

    let separated_info = value_info_with_dims(
        graph.outputs[graph.separated_index].field.bytes()?,
        &[1, STEMS as i64, 2, scaled_frames as i64],
    )?;
    let mut outputs_out: Vec<FieldOut<'_>> = Vec::with_capacity(graph.states.len() + 1);
    outputs_out.push(FieldOut::Owned(separated_info));
    for state in &graph.states {
        outputs_out.push(FieldOut::Raw(state.output_field.bytes()?));
    }

    let graph_name = format!("stemgen_unrolled_{hops_per_block}");
    let mut out = Vec::new();
    let mut emitted_nodes = false;
    let mut emitted_name = false;
    let mut emitted_init = false;
    let mut emitted_inputs = false;
    let mut emitted_outputs = false;
    for field in &graph.fields {
        match field.number {
            1 => {
                if !emitted_nodes {
                    for node in &nodes_out {
                        match node {
                            NodeOut::Raw(bytes) => push_bytes_field(&mut out, 1, bytes),
                            NodeOut::Owned(bytes) => push_bytes_field(&mut out, 1, bytes),
                        }
                    }
                    emitted_nodes = true;
                }
            }
            2 => {
                if !emitted_name {
                    push_string_field(&mut out, 2, &graph_name);
                    emitted_name = true;
                }
            }
            5 => {
                if !emitted_init {
                    for init in &initializers_out {
                        emit_field_out(&mut out, 5, init);
                    }
                    emitted_init = true;
                }
            }
            11 => {
                if !emitted_inputs {
                    for input in &inputs_out {
                        emit_field_out(&mut out, 11, input);
                    }
                    emitted_inputs = true;
                }
            }
            12 => {
                if !emitted_outputs {
                    for output in &outputs_out {
                        emit_field_out(&mut out, 12, output);
                    }
                    emitted_outputs = true;
                }
            }
            13 | 14 => {}
            _ => out.extend_from_slice(field.raw),
        }
    }
    if !emitted_nodes {
        for node in &nodes_out {
            match node {
                NodeOut::Raw(bytes) => push_bytes_field(&mut out, 1, bytes),
                NodeOut::Owned(bytes) => push_bytes_field(&mut out, 1, bytes),
            }
        }
    }
    if !emitted_name {
        push_string_field(&mut out, 2, &graph_name);
    }
    if !emitted_init {
        for init in &initializers_out {
            emit_field_out(&mut out, 5, init);
        }
    }
    if !emitted_inputs {
        for input in &inputs_out {
            emit_field_out(&mut out, 11, input);
        }
    }
    if !emitted_outputs {
        for output in &outputs_out {
            emit_field_out(&mut out, 12, output);
        }
    }
    Ok(out)
}

/// Build an N-hop StemgenRT graph in memory from the single-hop ONNX bytes.
///
/// `hops_per_block == 1` returns the original bytes after validating the base
/// graph interface.
pub fn unroll_stemgen_model(model_bytes: &[u8], hops_per_block: usize) -> Result<Vec<u8>> {
    unroll_stemgen_model_stopped(model_bytes, hops_per_block, None)
}

fn unroll_stemgen_model_stopped(
    model_bytes: &[u8],
    hops_per_block: usize,
    stop: Option<&AtomicBool>,
) -> Result<Vec<u8>> {
    validate_block_hops(hops_per_block)?;
    check_stop(stop)?;
    let model_fields = parse_fields(model_bytes).context("parse StemgenRT ONNX model")?;
    check_stop(stop)?;
    let mut graph_bytes = None;
    let mut graph_count = 0usize;
    for field in &model_fields {
        if field.number == 7 {
            graph_count += 1;
            let bytes = field.bytes().context("StemgenRT ModelProto graph field")?;
            graph_bytes = Some(bytes);
        }
    }
    if graph_count == 0 {
        bail!("StemgenRT ONNX model has no graph");
    }
    if graph_count > 1 {
        bail!("StemgenRT ONNX model has multiple graphs");
    }
    let graph_bytes = graph_bytes.expect("checked one graph");
    let base = parse_base_graph(graph_bytes)?;
    if hops_per_block == 1 {
        return Ok(model_bytes.to_vec());
    }
    let new_graph = transform_graph(&base, hops_per_block, stop)?;
    let mut out = Vec::with_capacity(model_bytes.len() + new_graph.len());
    let mut replaced = false;
    for field in &model_fields {
        if field.number == 7 {
            if !replaced {
                push_bytes_field(&mut out, 7, &new_graph);
                replaced = true;
            }
        } else {
            out.extend_from_slice(field.raw);
        }
    }
    Ok(out)
}

// ---------------------------------------------------------------------------
// Multi-hop session
// ---------------------------------------------------------------------------

/// A loaded N-hop StemgenRT session plus its carried recurrent states.
pub struct MultiHopSession {
    session: Session,
    states: Vec<State>,
    hops_per_block: usize,
}

fn check_session_shape(actual: &[i64], expected: &[i64], label: &str) -> Result<()> {
    if actual != expected {
        bail!("unexpected StemgenRT {label} shape: got {actual:?}, expected {expected:?}");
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
            let ValueType::Tensor { ty, shape, .. } = input.dtype() else {
                bail!("StemgenRT input '{STEMGEN_AUDIO_INPUT}' is not a tensor");
            };
            if *ty != TensorElementType::Float32 {
                bail!("StemgenRT input '{STEMGEN_AUDIO_INPUT}' must be float32, got {ty:?}");
            }
            check_session_shape(shape, &[1, 2, frames as i64], STEMGEN_AUDIO_INPUT)?;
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
            let ValueType::Tensor { ty, shape, .. } = output.dtype() else {
                bail!("StemgenRT output '{SEPARATED_OUTPUT}' is not a tensor");
            };
            if *ty != TensorElementType::Float32 {
                bail!("StemgenRT output '{SEPARATED_OUTPUT}' must be float32, got {ty:?}");
            }
            check_session_shape(
                shape,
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
    stop: Option<&AtomicBool>,
) -> Result<MultiHopSession> {
    check_stop(stop)?;
    let intra_threads = intra_threads_for(label, None)?;
    let builder = Session::builder(crate::session::environment()?)
        .context("StemgenRT ort Session::builder")?
        .with_optimization_level(GraphOptimizationLevel::Level3)
        .map_err(|e| anyhow!("StemgenRT ort optimization level: {e}"))?
        .with_intra_threads(intra_threads)
        .map_err(|e| anyhow!("StemgenRT ort intra threads: {e}"))?;
    check_stop(stop)?;
    let session = builder
        .with_inter_threads(1)
        .map_err(|e| anyhow!("StemgenRT ort inter threads: {e}"))?
        .with_execution_providers([ep])
        .map_err(|e| anyhow!("StemgenRT ort register EP '{label}': {e}"))?
        .commit_from_memory(model_bytes)
        .context("load unrolled StemgenRT ONNX")?;
    check_stop(stop)?;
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
    stop: Option<&AtomicBool>,
) -> Result<(MultiHopSession, &'static str)> {
    check_stop(stop)?;
    crate::session::environment()?;
    let unrolled = {
        let model_bytes = std::fs::read(weights)
            .with_context(|| format!("read StemgenRT ONNX {}", weights.display()))?;
        check_stop(stop)?;
        let unrolled = unroll_stemgen_model_stopped(&model_bytes, hops_per_block, stop)?;
        // `model_bytes` is dropped here before any ORT session is built.
        unrolled
    };
    check_stop(stop)?;
    let mut last_err = None;
    for (label, ep) in crate::ep::preferred_live_ep_cascade() {
        check_stop(stop)?;
        match commit_multi_session(&unrolled, hops_per_block, label, ep, stop) {
            Ok(session) => return Ok((session, label)),
            Err(err) => {
                if stop.is_some_and(|flag| flag.load(Ordering::Acquire)) {
                    return Err(err);
                }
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
    use std::path::PathBuf;

    fn tensor_value_info(name: &str, elem_type: u64, dims: &[i64]) -> Vec<u8> {
        let mut tensor = Vec::new();
        push_varint_field(&mut tensor, 1, elem_type);
        push_bytes_field(&mut tensor, 2, &encode_shape_dims(dims));
        let mut ty = Vec::new();
        push_bytes_field(&mut ty, 1, &tensor);
        let mut info = Vec::new();
        push_string_field(&mut info, 1, name);
        push_bytes_field(&mut info, 2, &ty);
        info
    }

    fn dynamic_tensor_value_info(name: &str) -> Vec<u8> {
        // Dimension with dim_param only (no dim_value), plus missing shape for
        // a second helper where needed.
        let mut dim = Vec::new();
        push_string_field(&mut dim, 2, "batch");
        let mut shape = Vec::new();
        push_bytes_field(&mut shape, 1, &dim);
        let mut tensor = Vec::new();
        push_varint_field(&mut tensor, 1, FLOAT_ELEM_TYPE);
        push_bytes_field(&mut tensor, 2, &shape);
        let mut ty = Vec::new();
        push_bytes_field(&mut ty, 1, &tensor);
        let mut info = Vec::new();
        push_string_field(&mut info, 1, name);
        push_bytes_field(&mut info, 2, &ty);
        info
    }

    fn float_weight(name: &str) -> Vec<u8> {
        let mut tensor = Vec::new();
        push_string_field(&mut tensor, 8, name);
        push_varint_field(&mut tensor, 1, 1);
        push_varint_field(&mut tensor, 2, FLOAT_ELEM_TYPE);
        push_bytes_field(&mut tensor, 9, &1.0f32.to_le_bytes());
        tensor
    }

    struct SyntheticSpec {
        inputs: Vec<Vec<u8>>,
        outputs: Vec<Vec<u8>>,
        initializers: Vec<Vec<u8>>,
        sparse_initializers: Vec<Vec<u8>>,
        nodes: Vec<Vec<u8>>,
        extra_graph_fields: Vec<Vec<u8>>,
        extra_model_fields: Vec<Vec<u8>>,
    }

    impl SyntheticSpec {
        fn default_model() -> Self {
            let mut constant = Vec::new();
            push_string_field(&mut constant, 1, "const_attr");
            push_varint_field(&mut constant, 3, 7);
            push_varint_field(&mut constant, 20, ATTRIBUTE_TYPE_INT);
            let constant_node = encode_node(
                "Constant",
                "const",
                &[],
                &["const_out".to_owned()],
                &[constant.clone()],
            );
            let body = encode_node(
                "Relu",
                "body",
                &[
                    STEMGEN_AUDIO_INPUT.to_owned(),
                    "state_a".to_owned(),
                    "const_out".to_owned(),
                    "shared_weight".to_owned(),
                ],
                &["separated_chunk".to_owned(), "next_state_a".to_owned()],
                &[constant],
            );
            Self {
                inputs: vec![
                    tensor_value_info(STEMGEN_AUDIO_INPUT, FLOAT_ELEM_TYPE, &[1, 2, HOP as i64]),
                    tensor_value_info("state_a", FLOAT_ELEM_TYPE, &[1, 1]),
                ],
                outputs: vec![
                    tensor_value_info(
                        "separated_chunk",
                        FLOAT_ELEM_TYPE,
                        &[1, STEMS as i64, 2, HOP as i64],
                    ),
                    tensor_value_info("next_state_a", FLOAT_ELEM_TYPE, &[1, 1]),
                ],
                initializers: vec![float_weight("shared_weight")],
                sparse_initializers: Vec::new(),
                nodes: vec![constant_node, body],
                extra_graph_fields: Vec::new(),
                extra_model_fields: Vec::new(),
            }
        }

        fn graph_bytes(&self) -> Vec<u8> {
            let mut graph = Vec::new();
            push_string_field(&mut graph, 2, "synthetic");
            for node in &self.nodes {
                push_bytes_field(&mut graph, 1, node);
            }
            for init in &self.initializers {
                push_bytes_field(&mut graph, 5, init);
            }
            for input in &self.inputs {
                push_bytes_field(&mut graph, 11, input);
            }
            for output in &self.outputs {
                push_bytes_field(&mut graph, 12, output);
            }
            for sparse in &self.sparse_initializers {
                push_bytes_field(&mut graph, 15, sparse);
            }
            for field in &self.extra_graph_fields {
                graph.extend_from_slice(field);
            }
            graph
        }

        fn model_bytes(&self) -> Vec<u8> {
            let mut model = Vec::new();
            push_varint_field(&mut model, 1, 8);
            let mut opset = Vec::new();
            push_string_field(&mut opset, 1, "");
            push_varint_field(&mut opset, 2, 13);
            push_bytes_field(&mut model, 8, &opset);
            push_bytes_field(&mut model, 7, &self.graph_bytes());
            for field in &self.extra_model_fields {
                model.extend_from_slice(field);
            }
            model
        }
    }

    fn synthetic_model() -> Vec<u8> {
        SyntheticSpec::default_model().model_bytes()
    }

    fn model_graph_field(bytes: &[u8]) -> Vec<u8> {
        let fields = parse_fields(bytes).expect("parse model");
        for field in fields.into_iter().rev() {
            if field.number == 7 {
                let graph = field.bytes().expect("graph bytes");
                parse_fields(graph).expect("structurally valid graph fields");
                return graph.to_vec();
            }
        }
        panic!("model has no graph field");
    }

    fn parse_model_nodes(bytes: &[u8]) -> Vec<ParsedNode<'_>> {
        let model_fields = parse_fields(bytes).expect("parse model");
        let graph_bytes = model_fields
            .iter()
            .find(|field| field.number == 7)
            .expect("graph")
            .bytes()
            .expect("graph bytes");
        let graph_fields = parse_fields(graph_bytes).expect("parse graph");
        graph_fields
            .iter()
            .filter(|field| field.number == 1)
            .map(|field| ParsedNode::parse(field.bytes().expect("node bytes")).expect("node"))
            .collect()
    }

    fn parse_model_initializer_names(bytes: &[u8]) -> Vec<String> {
        let model_fields = parse_fields(bytes).expect("parse model");
        let graph_bytes = model_fields
            .iter()
            .find(|field| field.number == 7)
            .expect("graph")
            .bytes()
            .expect("graph bytes");
        let graph_fields = parse_fields(graph_bytes).expect("parse graph");
        graph_fields
            .iter()
            .filter(|field| field.number == 5)
            .filter_map(|field| {
                parse_tensor_name(field.bytes().expect("tensor bytes")).expect("tensor name")
            })
            .collect()
    }

    #[test]
    fn wire_parser_handles_all_supported_wire_types_and_rejects_malformed() {
        let mut message = Vec::new();
        push_varint_field(&mut message, 1, 300);
        push_tag(&mut message, 2, 1);
        message.extend_from_slice(&[1, 2, 3, 4, 5, 6, 7, 8]);
        push_bytes_field(&mut message, 3, b"hello");
        push_tag(&mut message, 4, 5);
        message.extend_from_slice(&[9, 10, 11, 12]);
        let fields = parse_fields(&message).expect("parse all wire types");
        assert_eq!(fields.len(), 4);
        assert_eq!(fields[0].varint().expect("varint"), 300);
        assert!(fields[1].bytes().is_err());
        assert_eq!(fields[2].string().expect("string"), "hello");

        let empty = parse_fields(&[]).expect("empty message");
        assert!(empty.is_empty());
        let bad_wire = [0x1b]; // field 3, group wire type 3
        assert!(parse_fields(&bad_wire).is_err());
        assert!(parse_fields(&[0x0a, 0x05, 0x01]).is_err());
        assert!(parse_fields(&[0x80]).is_err());
        assert!(parse_fields(&[0x00]).is_err());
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
    fn unroll_one_hop_preserves_original_bytes_after_validation() {
        let bytes = synthetic_model();
        assert_eq!(unroll_stemgen_model(&bytes, 1).expect("one hop"), bytes);

        let mut spec = SyntheticSpec::default_model();
        spec.inputs[0] = tensor_value_info(STEMGEN_AUDIO_INPUT, FLOAT_ELEM_TYPE, &[1, 2, 64]);
        let error = unroll_stemgen_model(&spec.model_bytes(), 1)
            .expect_err("invalid ABI rejected for one hop")
            .to_string();
        assert!(error.contains("audio_chunk"), "{error}");
    }

    #[test]
    fn unroll_two_hops_clones_body_and_chains_state() {
        let bytes = synthetic_model();
        let unrolled = unroll_stemgen_model(&bytes, 2).expect("unroll two hops");
        let nodes = parse_model_nodes(&unrolled);
        let ops: Vec<&str> = nodes.iter().map(|node| node.op_type.as_str()).collect();
        assert_eq!(
            ops,
            vec!["Constant", "Slice", "Slice", "Relu", "Relu", "Concat", "Identity"],
            "unexpected unrolled node sequence"
        );
        let init_names = parse_model_initializer_names(&unrolled);
        assert_eq!(
            init_names
                .iter()
                .filter(|name| name.starts_with("slice_"))
                .count(),
            6
        );
        let relu_inputs: Vec<&[String]> = nodes
            .iter()
            .filter(|node| node.op_type == "Relu")
            .map(|node| node.inputs.as_slice())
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
            init_names
                .iter()
                .filter(|name| *name == "shared_weight")
                .count(),
            1,
            "initializer must be shared, not cloned per hop"
        );
        assert_eq!(
            nodes
                .iter()
                .filter(|node| node.op_type == "Constant")
                .count(),
            1,
            "constant node must be shared, not cloned per hop"
        );
        let graph = model_graph_field(&unrolled);
        let graph_fields = parse_fields(&graph).expect("graph fields");
        let inputs: Vec<TensorInfo> = graph_fields
            .iter()
            .filter(|field| field.number == 11)
            .map(|field| parse_tensor_info(field.bytes().expect("input")).expect("info"))
            .collect();
        let outputs: Vec<TensorInfo> = graph_fields
            .iter()
            .filter(|field| field.number == 12)
            .map(|field| parse_tensor_info(field.bytes().expect("output")).expect("info"))
            .collect();
        assert_eq!(inputs[0].name, STEMGEN_AUDIO_INPUT);
        assert_eq!(
            inputs[0].shape,
            Some(vec![
                DimSpec::Value(1),
                DimSpec::Value(2),
                DimSpec::Value(2 * HOP as i64)
            ])
        );
        assert_eq!(outputs[0].name, "separated_chunk");
        assert_eq!(
            outputs[0].shape,
            Some(vec![
                DimSpec::Value(1),
                DimSpec::Value(STEMS as i64),
                DimSpec::Value(2),
                DimSpec::Value(2 * HOP as i64)
            ])
        );
        let concat = nodes
            .iter()
            .find(|node| node.op_type == "Concat")
            .expect("concat");
        assert_eq!(
            concat.inputs,
            vec!["0/separated_chunk", "1/separated_chunk"]
        );
        let identity = nodes
            .iter()
            .find(|node| node.op_type == "Identity")
            .expect("identity");
        assert_eq!(identity.inputs, vec!["1/next_state_a"]);
        assert_eq!(identity.outputs, vec!["next_state_a"]);
        // Attributes stay opaque and both cloned bodies keep their attribute.
        assert_eq!(
            nodes
                .iter()
                .filter(|node| node.op_type == "Relu")
                .map(|node| node.fields.iter().filter(|f| f.number == 5).count())
                .collect::<Vec<_>>(),
            vec![1, 1]
        );
    }

    #[test]
    fn unroll_preserves_unknown_fields_in_model_and_graph() {
        let mut spec = SyntheticSpec::default_model();
        let mut model_unknown = Vec::new();
        push_bytes_field(&mut model_unknown, 77, b"model-extra");
        spec.extra_model_fields.push(model_unknown);
        let mut graph_unknown = Vec::new();
        push_bytes_field(&mut graph_unknown, 78, b"graph-extra");
        spec.extra_graph_fields.push(graph_unknown);
        let unrolled = unroll_stemgen_model(&spec.model_bytes(), 2).expect("unroll");
        let model_fields = parse_fields(&unrolled).expect("model fields");
        assert!(model_fields
            .iter()
            .any(|field| field.number == 77 && field.bytes().expect("bytes") == b"model-extra"));
        let graph = model_graph_field(&unrolled);
        let graph_fields = parse_fields(&graph).expect("graph fields");
        assert!(graph_fields
            .iter()
            .any(|field| field.number == 78 && field.bytes().expect("bytes") == b"graph-extra"));
    }

    #[test]
    fn unroll_rejects_missing_or_invalid_interface_tensors() {
        let mut spec = SyntheticSpec::default_model();
        spec.outputs
            .retain(|output| parse_tensor_info(output).expect("output").name != "next_state_a");
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("missing next output rejected")
            .to_string();
        assert!(error.contains("next_state_a"), "{error}");

        // Wrong element type on the audio input.
        let mut spec = SyntheticSpec::default_model();
        spec.inputs[0] = tensor_value_info(STEMGEN_AUDIO_INPUT, 11, &[1, 2, HOP as i64]);
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("non-float audio input rejected")
            .to_string();
        assert!(error.contains("float"), "{error}");

        // Wrong audio shape.
        let mut spec = SyntheticSpec::default_model();
        spec.inputs[0] = tensor_value_info(STEMGEN_AUDIO_INPUT, FLOAT_ELEM_TYPE, &[1, 2, 256]);
        assert!(unroll_stemgen_model(&spec.model_bytes(), 2).is_err());

        // Dynamic state input dimension.
        let mut spec = SyntheticSpec::default_model();
        spec.inputs[1] = dynamic_tensor_value_info("state_a");
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("dynamic state dim rejected")
            .to_string();
        assert!(error.contains("dynamic"), "{error}");

        // State input/output shape mismatch.
        let mut spec = SyntheticSpec::default_model();
        spec.outputs[1] = tensor_value_info("next_state_a", FLOAT_ELEM_TYPE, &[1, 2]);
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("state shape mismatch rejected")
            .to_string();
        assert!(error.contains("shape"), "{error}");

        // Non-float state output.
        let mut spec = SyntheticSpec::default_model();
        spec.outputs[1] = tensor_value_info("next_state_a", 6, &[1, 1]);
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("non-float state output rejected")
            .to_string();
        assert!(error.contains("float"), "{error}");

        // States must exist.
        let mut spec = SyntheticSpec::default_model();
        spec.inputs.truncate(1);
        spec.outputs.truncate(1);
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("no states rejected")
            .to_string();
        assert!(error.contains("no recurrent state inputs"), "{error}");
    }

    #[test]
    fn unroll_rejects_generated_name_collisions_in_all_definition_kinds() {
        // Existing initializer collides with a generated Slice initializer.
        let mut spec = SyntheticSpec::default_model();
        spec.initializers.push(float_weight("slice_start_0"));
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("slice initializer collision rejected")
            .to_string();
        assert!(error.contains("collides"), "{error}");

        // Existing node output collides with a cloned hop output.
        let mut spec = SyntheticSpec::default_model();
        spec.nodes.push(encode_node(
            "Identity",
            "extra",
            &["shared_weight".to_owned()],
            &["1/separated_chunk".to_owned()],
            &[],
        ));
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("hop output collision rejected")
            .to_string();
        assert!(error.contains("collides"), "{error}");

        // Existing sparse initializer collides with a generated Slice name.
        let mut spec = SyntheticSpec::default_model();
        let mut sparse = Vec::new();
        push_bytes_field(&mut sparse, 1, &float_weight("slice_axis_0"));
        push_bytes_field(&mut sparse, 2, &float_weight("sparse_indices"));
        spec.sparse_initializers.push(sparse);
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("sparse collision rejected")
            .to_string();
        assert!(error.contains("collides"), "{error}");

        // Existing node name collides with a generated Concat node.
        let mut spec = SyntheticSpec::default_model();
        spec.nodes.push(encode_node(
            "Identity",
            "concat_sep",
            &["shared_weight".to_owned()],
            &["extra_out".to_owned()],
            &[],
        ));
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("node name collision rejected")
            .to_string();
        assert!(error.contains("node name"), "{error}");
    }

    #[test]
    fn unroll_rejects_state_outputs_without_a_cloned_node_producer() {
        // State output supplied by a shared Constant.
        let mut spec = SyntheticSpec::default_model();
        spec.nodes[0] = encode_node(
            "Constant",
            "const",
            &[],
            &["const_out".to_owned(), "next_state_a".to_owned()],
            &[],
        );
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("constant state producer rejected")
            .to_string();
        assert!(error.contains("shared Constant"), "{error}");

        // State output listed as a graph output but not produced by any node.
        let mut spec = SyntheticSpec::default_model();
        let body = encode_node(
            "Relu",
            "body",
            &[
                STEMGEN_AUDIO_INPUT.to_owned(),
                "state_a".to_owned(),
                "const_out".to_owned(),
                "shared_weight".to_owned(),
            ],
            &["separated_chunk".to_owned()],
            &[],
        );
        spec.nodes[1] = body;
        let error = unroll_stemgen_model(&spec.model_bytes(), 2)
            .expect_err("missing producer rejected")
            .to_string();
        assert!(
            error.contains("not produced by a cloned graph node"),
            "{error}"
        );
    }

    #[test]
    fn unroll_stop_flag_cancels_before_work() {
        let stop = AtomicBool::new(true);
        let error = unroll_stemgen_model_stopped(&synthetic_model(), 2, Some(&stop))
            .expect_err("stopped build rejected")
            .to_string();
        assert!(error.contains("cancelled"), "{error}");
    }

    #[test]
    fn unroll_rejects_model_without_graph_and_multiple_graphs() {
        let mut no_graph = Vec::new();
        push_varint_field(&mut no_graph, 1, 8);
        assert!(unroll_stemgen_model(&no_graph, 2).is_err());

        let mut duplicate = synthetic_model();
        let graph = model_graph_field(&duplicate);
        push_bytes_field(&mut duplicate, 7, &graph);
        let error = unroll_stemgen_model(&duplicate, 2)
            .expect_err("multiple graphs rejected")
            .to_string();
        assert!(error.contains("multiple graphs"), "{error}");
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
        let (mut multi, _) =
            load_multi_session(&model, BLOCK_HOPS, None).expect("multi-hop session");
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
