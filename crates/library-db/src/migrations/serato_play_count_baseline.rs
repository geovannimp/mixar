use super::{execute, table_columns, MigrationError, SERATO_PLAY_COUNT_BASELINE_VERSION};
use crate::entity::tracks;
use sea_orm::{ColumnTrait, DatabaseConnection, EntityName};
pub(super) struct SeratoPlayCountBaseline;
migration!(SeratoPlayCountBaseline, SERATO_PLAY_COUNT_BASELINE_VERSION);
fn up_impl(conn: &DatabaseConnection) -> Result<(), MigrationError> {
    let table = tracks::Entity.table_name();
    let baseline = tracks::Column::SeratoPlayCountBaseline
        .as_column_ref()
        .1
        .to_string();
    if table_columns(conn, SERATO_PLAY_COUNT_BASELINE_VERSION, table)?
        .iter()
        .any(|(column, _)| column == &baseline)
    {
        return Ok(());
    }
    execute(
        conn,
        SERATO_PLAY_COUNT_BASELINE_VERSION,
        format!(r#"ALTER TABLE "{table}" ADD COLUMN "{baseline}" INTEGER NOT NULL DEFAULT 0"#),
    )
}
#[cfg(test)]
mod tests {
    use super::*;
    use sea_orm::{ConnectionTrait, DatabaseBackend, Statement};
    fn baseline(conn: &DatabaseConnection, id: &str) -> i64 {
        conn.query_one_raw(Statement::from_sql_and_values(
            DatabaseBackend::Sqlite,
            "SELECT serato_play_count_baseline FROM tracks WHERE id = ?",
            [id.into()],
        ))
        .unwrap()
        .unwrap()
        .try_get("", "serato_play_count_baseline")
        .unwrap()
    }
    fn insert_track(conn: &DatabaseConnection, id: &str) {
        execute(
            conn,
            SERATO_PLAY_COUNT_BASELINE_VERSION,
            format!(
                "INSERT INTO tracks (id, source_type, source_ref, added_at, updated_at) \
                 VALUES ('{id}', 'file', '{id}', 'now', 'now')"
            ),
        )
        .unwrap();
    }
    #[test]
    fn serato_play_count_baseline_defaults_to_zero_in_a_fresh_database() {
        let db = crate::db::open_in_memory().unwrap();
        let conn = db.conn().unwrap();
        let conn = conn.as_connection();
        insert_track(conn, "t1");
        assert_eq!(baseline(conn, "t1"), 0);
    }
    #[test]
    fn serato_play_count_baseline_is_added_to_an_existing_database() {
        let conn = sea_orm::Database::connect("sqlite::memory:").unwrap();
        execute(
            &conn,
            SERATO_PLAY_COUNT_BASELINE_VERSION,
            r#"CREATE TABLE "tracks" (
                "id" varchar NOT NULL PRIMARY KEY,
                "source_type" varchar NOT NULL,
                "source_ref" varchar NOT NULL,
                "added_at" varchar NOT NULL,
                "updated_at" varchar NOT NULL
            )"#,
        )
        .unwrap();
        insert_track(&conn, "t1");
        up_impl(&conn).unwrap();
        assert_eq!(baseline(&conn, "t1"), 0);
        // Re-running the step must not fail or invent a second column.
        up_impl(&conn).unwrap();
        assert_eq!(baseline(&conn, "t1"), 0);
    }
}
