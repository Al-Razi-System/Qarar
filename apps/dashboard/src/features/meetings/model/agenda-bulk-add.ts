export type BulkAddFailure = { topicId: string; message: string };
export type BulkAddResult = { added: string[]; failed: BulkAddFailure[] };

/**
 * Adds the chosen topics to a meeting's agenda one after another, in the order chosen, so their agenda order
 * follows the selection. One topic failing (it was listed elsewhere meanwhile, say) does not stop the rest;
 * each failure keeps its own message so the screen can name the topic.
 */
export async function addAgendaItemsInOrder(
  topicIds: string[],
  add: (topicId: string) => Promise<void>,
  describeError: (error: unknown) => string,
  onProgress?: (done: number, total: number) => void,
): Promise<BulkAddResult> {
  const added: string[] = []; const failed: BulkAddFailure[] = [];
  for (const [index, topicId] of topicIds.entries()) {
    try { await add(topicId); added.push(topicId); }
    catch (error) { failed.push({ topicId, message: describeError(error) }); }
    onProgress?.(index + 1, topicIds.length);
  }
  return { added, failed };
}
