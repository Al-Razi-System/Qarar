/**
 * A stale-version conflict: the record changed since it was loaded. The database raises PT409
 * (PostgREST answers 409 once); older functions raised 40001, which PostgREST retries forever, so
 * both are accepted while any deployment still carries the old code.
 */
export function isConflictCode(code: string | null | undefined) {
  return code === "PT409" || code === "40001";
}
