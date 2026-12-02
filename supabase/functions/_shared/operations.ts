import { AppError, worker } from './backend.ts';
import type { Row } from './backend.ts';
import { removePaths } from './media.ts';
import { deleteAuthUser } from './auth.ts';

// Publication fees/refunds are single PostgreSQL transactions.
// Only erasure spans Auth, private Storage and community records.
export async function finishAccountDeletion(id: string, subject: string): Promise<Row> {
  const op = await worker('operation.get', { id });
  if (op.subject !== subject) throw new AppError('forbidden', 'This account request is unavailable.', 403);
  if (op.state === 'completed') return { deleted: true, status: 'completed', operation_id: id };
  const blockers = await worker('account.blockers', { id });
  if (Number(blockers.count) > 0) return { status: 'pending', operation_id: id, message: 'Existing account operations are being completed.' };
  // Account is already deletion_pending. A retry after partial erasure uses
  // the same durable operation; no platform account/login is involved.
  const media = await worker('account.media', { id });
  await removePaths((media.paths ?? []) as string[]);
  await deleteAuthUser(subject);
  if (op.state !== 'charged') await worker('operation.state', { id, state: 'charged', reference: id });
  const result = await worker('account.finish', { id });
  return { ...result, status: 'completed', operation_id: id };
}
