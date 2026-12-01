-- Gesamter Diskussionsbaum eines Tables für die Baumansicht.
--
-- Die RLS auf blocks zeigt abgelehnte Vorschläge nur Mitgliedern des jeweiligen Branches.
-- Wer einem Fork folgt, verlässt aber den Haupt-Branch und verlöre so dessen Geschichte.
-- Diese Funktion liefert deshalb alle abgeschlossenen Blöcke des Tables an jeden, der den
-- Table sehen darf. Offene Vorschläge der laufenden Runde bleiben wie bisher geschützt.

create function get_table_tree(p_table uuid)
returns table (
  id              uuid,
  table_id        uuid,
  branch_id       uuid,
  parent_block_id uuid,
  author_id       uuid,
  display_name    text,
  body            text,
  round           int,
  status          text,
  votes_count     int,
  created_at      timestamptz
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not (is_public_table(p_table) or is_table_member(p_table)) then
    raise exception 'table not found';
  end if;

  return query
    select bl.id, bl.table_id, bl.branch_id, bl.parent_block_id, bl.author_id, p.display_name,
           bl.body, bl.round, bl.status, bl.votes_count, bl.created_at
      from blocks bl
      left join profiles p on p.id = bl.author_id
     where bl.table_id = p_table
       and not bl.is_none
       and (
         bl.status in ('winner', 'forked', 'dropped')
         or bl.author_id = auth.uid()
         or (bl.status = 'proposed'
             and is_branch_member(bl.branch_id)
             and proposals_revealed(bl.branch_id, bl.round))
       )
     order by bl.round, bl.created_at;
end $$;

grant execute on function get_table_tree(uuid) to authenticated;
