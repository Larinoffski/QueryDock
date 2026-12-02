# DELETE is always refused. UPDATE is refused too, except the reference-nulling the foreign keys do
# (on_delete: :nullify) when an organization or actor is deleted: only organization_id or actor_id
# may change, and only to NULL.
class MakeAuditEventsAppendOnly < ActiveRecord::Migration[8.1]
  def up
    safety_assured do
      execute <<~SQL
        CREATE FUNCTION audit_events_append_only() RETURNS trigger AS $$
        BEGIN
          IF TG_OP = 'UPDATE'
             AND (to_jsonb(NEW) - 'organization_id' - 'actor_id') = (to_jsonb(OLD) - 'organization_id' - 'actor_id')
             AND (NEW.organization_id IS NULL OR NEW.organization_id = OLD.organization_id)
             AND (NEW.actor_id IS NULL OR NEW.actor_id = OLD.actor_id) THEN
            RETURN NEW;
          END IF;
          RAISE EXCEPTION 'audit_events is append-only: % is not allowed', TG_OP;
        END;
        $$ LANGUAGE plpgsql;
      SQL
      execute <<~SQL
        CREATE TRIGGER audit_events_append_only
          BEFORE UPDATE OR DELETE ON audit_events
          FOR EACH ROW EXECUTE FUNCTION audit_events_append_only();
      SQL
    end
  end

  def down
    safety_assured do
      execute "DROP TRIGGER audit_events_append_only ON audit_events"
      execute "DROP FUNCTION audit_events_append_only()"
    end
  end
end
