<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_once __DIR__ . '/_util.php';

require_role(['ADMIN','MANAGEMENT','OPERATIONS','FINANCE','SALES']); // access gate
require_method('POST');

$conn = db();
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

$body = read_json_body();

$costingId = must_str($body['costing_id'] ?? null, 'costing_id');
$action    = strtoupper(must_str($body['action'] ?? null, 'action')); // SUBMIT | VALIDATE | APPROVE | REJECT
$reason    = norm_str($body['reason'] ?? null);

$userId = get_session_user_id();
$role   = strtoupper(get_session_role());

function deny(string $msg): void {
  json_out(['ok' => false, 'error' => $msg], 403);
}

function can(string $role, string $action): bool {
  $policy = [
    'SUBMIT'   => ['ADMIN','SALES','OPERATIONS','MANAGEMENT'],
    'VALIDATE' => ['ADMIN','MANAGEMENT','LEAD'],          // adjust to your real roles
    'APPROVE'  => ['ADMIN','FINANCE','MANAGEMENT'],
    'REJECT'   => ['ADMIN','FINANCE','MANAGEMENT','LEAD'],
  ];
  return in_array($role, $policy[$action] ?? [], true);
}

if (!can($role, $action)) {
  deny("Role {$role} is not permitted to perform {$action}");
}

$conn->begin_transaction();

try {
  // fetch costing
  $st = $conn->prepare("
    SELECT costing_id, operations_file_reference, status
    FROM costing_master
    WHERE costing_id = ?
    LIMIT 1
  ");
  $st->bind_param('s', $costingId);
  $st->execute();
  $row = $st->get_result()->fetch_assoc();

  if (!$row) {
    $conn->rollback();
    json_out(['ok' => false, 'error' => 'Costing not found'], 404);
  }

  $status = (string)$row['status'];
  $opsRef = (string)$row['operations_file_reference'];

  if ($action === 'SUBMIT') {
    // DRAFT/REJECTED -> SUBMITTED_FOR_VALIDATION
    if (!in_array($status, ['DRAFT','REJECTED'], true)) {
      $conn->rollback();
      json_out(['ok' => false, 'error' => "Cannot submit from status {$status}"], 409);
    }

    $upd = $conn->prepare("
      UPDATE costing_master
      SET status='SUBMITTED_FOR_VALIDATION'
      WHERE costing_id=? LIMIT 1
    ");
    $upd->bind_param('s', $costingId);
    $upd->execute();
  }

  elseif ($action === 'VALIDATE') {
    // SUBMITTED_FOR_VALIDATION -> SUBMITTED_FOR_APPROVAL
    if ($status !== 'SUBMITTED_FOR_VALIDATION') {
      $conn->rollback();
      json_out(['ok' => false, 'error' => "Cannot validate from status {$status}"], 409);
    }

    $upd = $conn->prepare("
      UPDATE costing_master
      SET status='SUBMITTED_FOR_APPROVAL',
          validated_by_user_id=?,
          validated_at=NOW()
      WHERE costing_id=? LIMIT 1
    ");
    $upd->bind_param('is', $userId, $costingId);
    $upd->execute();
  }

  elseif ($action === 'APPROVE') {
    // SUBMITTED_FOR_APPROVAL -> APPROVED_LOCKED
    if ($status !== 'SUBMITTED_FOR_APPROVAL') {
      $conn->rollback();
      json_out(['ok' => false, 'error' => "Cannot approve from status {$status}"], 409);
    }

    // 1) approve + lock costing
    $upd = $conn->prepare("
      UPDATE costing_master
      SET status='APPROVED_LOCKED',
          approved_by_user_id=?,
          approved_at=NOW(),
          locked_at=NOW()
      WHERE costing_id=? LIMIT 1
    ");
    $upd->bind_param('is', $userId, $costingId);
    $upd->execute();

    // 2) fetch costing_ref + total_ht (source of truth)
    $st2 = $conn->prepare("
      SELECT costing_ref, total_ht
      FROM costing_master
      WHERE costing_id = ?
      LIMIT 1
    ");
    $st2->bind_param('s', $costingId);
    $st2->execute();
    $cm = $st2->get_result()->fetch_assoc();

    if (!$cm) {
      $conn->rollback();
      json_out(['ok' => false, 'error' => 'Costing not found after approve'], 500);
    }

    $costingRef = (string)$cm['costing_ref'];
    $totalHT    = (float)$cm['total_ht'];

    // 3) push costing_ref + total_ht into operations_file_master
    // NOTE: requires operations_file_master columns: costing_ref, total_ht
    $updOps = $conn->prepare("
      UPDATE operations_file_master
      SET costing_ref = ?,
          total_ht = ?
      WHERE operations_file_reference = ?
      LIMIT 1
    ");
    $updOps->bind_param('sds', $costingRef, $totalHT, $opsRef);
    $updOps->execute();
  }

  elseif ($action === 'REJECT') {
    // Submitted states -> REJECTED
    if (!in_array($status, ['SUBMITTED_FOR_VALIDATION','SUBMITTED_FOR_APPROVAL'], true)) {
      $conn->rollback();
      json_out(['ok' => false, 'error' => "Cannot reject from status {$status}"], 409);
    }

    $newRemarks = $reason ? ("REJECTION: " . $reason) : "REJECTED";

    $upd = $conn->prepare("
      UPDATE costing_master
      SET status='REJECTED',
          remarks = CONCAT(COALESCE(remarks,''), '\n', ?)
      WHERE costing_id=? LIMIT 1
    ");
    $upd->bind_param('ss', $newRemarks, $costingId);
    $upd->execute();
  }

  else {
    $conn->rollback();
    json_out(['ok' => false, 'error' => 'Invalid action'], 422);
  }

  $conn->commit();
  json_out(['ok' => true, 'message' => 'Transition applied']);

} catch (Throwable $e) {
  if ($conn->in_transaction) $conn->rollback();
  json_out(['ok' => false, 'error' => 'Transition failed', 'detail' => $e->getMessage()], 500);
}
