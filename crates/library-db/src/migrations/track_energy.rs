use sea_orm::{ColumnTrait, DatabaseConnection, EntityName};

use crate::entity::tracks;

use super::{execute, table_columns, MigrationError, TRACK_ENERGY_VERSION};

pub(super) struct TrackEnergy;

migration!(TrackEnergy, TRACK_ENERGY_VERSION);

fn up_impl(conn: &DatabaseConnection) -> Result<(), MigrationError> {
    let table = tracks::Entity.table_name();
    let energy = tracks::Column::Energy.as_column_ref().1.to_string();
    if table_columns(conn, TRACK_ENERGY_VERSION, table)?
        .iter()
        .any(|(column, _)| column == &energy)
    {
        return Ok(());
    }
    execute(
        conn,
        TRACK_ENERGY_VERSION,
        format!(r#"ALTER TABLE "{table}" ADD COLUMN "{energy}" INTEGER"#),
    )
}
