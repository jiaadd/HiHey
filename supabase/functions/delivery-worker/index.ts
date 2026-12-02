import { AppError, failResponse, json, readBody, requireJobSecret, worker } from '../_shared/backend.ts';
import type { Row } from '../_shared/backend.ts';
import { removePaths } from '../_shared/media.ts';
import { finishAccountDeletion } from '../_shared/operations.ts';

export async function handleWorker(req: Request): Promise<Response> {
  try {
    await requireJobSecret(req);
    if (req.method !== 'POST') throw new AppError('method_not_allowed', 'Use POST for the worker.', 405);
    const body = await readBody(req), task = body.task ?? 'all';
    if (!['all','operations','cleanup'].includes(String(task))) throw new AppError('invalid_request', 'This worker task is unavailable.');
    const summary = { operations_processed: 0, operations_pending: 0 };
    if (task === 'all' || task === 'cleanup') {
      const claimed = await worker('cleanup.claim');
      for (const item of (claimed.items ?? []) as Row[]) {
        await removePaths([String(item.path)]);
        await worker('cleanup.finish', { id: item.id });
      }
    }
    if (task === 'all' || task === 'operations') {
      const pending = await worker('operation.pending');
      for (const item of (pending.items ?? []) as Row[]) {
        try {
          if (item.kind !== 'delete_account') continue;
          const result = await finishAccountDeletion(String(item.id), String(item.subject));
          if (result.status === 'pending' || result.status === 'refunding') summary.operations_pending++; else summary.operations_processed++;
        } catch { summary.operations_pending++; } // Durable DB state remains retryable; no secrets are logged.
      }
    }
    return json({ data: summary });
  } catch (error) { return failResponse(error); }
}
if (import.meta.main) Deno.serve(handleWorker);
