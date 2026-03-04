<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';

require_role(['ADMIN','SALES','MANAGEMENT','FINANCE','OPERATIONS']);

header('Content-Type: application/json; charset=utf-8');
$conn = db();
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

try {
  // Adjust statuses to match YOUR costing_master enum values.
  // You said "approved costing first" — use the final locked/approved status in your workflow.
  $approvedStatuses = ['APPROVED', 'APPROVED_LOCKED'];

  $in = implode(',', array_fill(0, count($approvedStatuses), '?'));

  $sql = "
    SELECT
      cm.costing_id,
      cm.costing_ref,
      cm.operations_file_reference,
      cm.client_id,
      cm.client_name_cached,
      cm.total_ttc,
      cm.currency,
      cm.status,
      cm.approved_at
    FROM costing_master cm
    WHERE cm.status IN ($in)
    ORDER BY cm.approved_at DESC, cm.created_at DESC
    LIMIT 500
  ";
  $stmt = $conn->prepare($sql);

  $types = str_repeat('s', count($approvedStatuses));
  $stmt->bind_param($types, ...$approvedStatuses);
  $stmt->execute();
  $rows = $stmt->get_result()->fetch_all(MYSQLI_ASSOC);

  echo json_encode(['ok' => true, 'items' => $rows], JSON_UNESCAPED_UNICODE);
} catch (Throwable $e) {
  http_response_code(500);
  echo json_encode(['ok' => false, 'message' => 'Failed to load approved costings']);
}
