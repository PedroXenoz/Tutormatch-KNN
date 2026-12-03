import 'package:postgres/postgres.dart';

Future<bool> isBlockedPair(
  Pool<Object?> pool,
  int firstUserId,
  int secondUserId, {
  Session? session,
}) async {
  if (firstUserId == secondUserId) return false;
  const query =
      'SELECT EXISTS (SELECT 1 FROM blocks WHERE '
      '(blocker_id = \$1 AND blocked_id = \$2) OR '
      '(blocker_id = \$2 AND blocked_id = \$1))';
  final rows = session == null
      ? await pool.execute(query, parameters: [firstUserId, secondUserId])
      : await session.execute(query, parameters: [firstUserId, secondUserId]);
  return rows.first[0] as bool;
}
