<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_once __DIR__ . '/_util.php';

require_role(['ADMIN','MANAGEMENT','SALES']);
require_method('POST');
header('Content-Type: application/json; charset=utf-8');

$conn = db();
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

$body = read_json_body();
$simId = (int)($body['id'] ?? 0);
if ($simId <= 0) json_out(['ok'=>false,'error'=>'id required'], 400);

$userId = (int)($_SESSION['auth']['user_id'] ?? 0);
$role   = strtoupper((string)($_SESSION['auth']['role'] ?? ''));

$qValidity = trim((string)($body['q_validity'] ?? ''));
$qTerms    = trim((string)($body['q_terms'] ?? ''));
$qCurrency = strtoupper(trim((string)($body['q_currency'] ?? 'XAF')));
$qFx       = (float)($body['q_fx_rate'] ?? 1.0);
$qBank     = (string)($body['q_bank_details'] ?? null);
$qHeader   = (string)($body['q_header_note'] ?? null);

$conn->begin_transaction();
try {
  $st = $conn->prepare("SELECT simulation_ref, status, quote_ref FROM marginpricing_simulations WHERE id=? LIMIT 1");
  $st->bind_param('i', $simId);
  $st->execute();
  $sim = $st->get_result()->fetch_assoc();
  if (!$sim) throw new RuntimeException('Simulation not found');

  $cur = strtoupper((string)$sim['status']);
  if (!in_array($cur, ['APPROVED','QUOTED'], true)) {
    throw new RuntimeException("Can only generate quote from APPROVED (now $cur)");
  }

  $quoteRef = (string)($sim['quote_ref'] ?? '');
  if ($quoteRef === '') {
    // simple sequence: SLAS-QU-YYYYMMDD-XXXX
    $quoteRef = 'SLAS-QU-' . date('Ymd') . '-' . str_pad((string)random_int(0, 9999), 4, '0', STR_PAD_LEFT);
  }

  $to = 'QUOTED';
  $up = $conn->prepare("
    UPDATE marginpricing_simulations SET
      status='QUOTED',
      quote_ref=?,
      quoted_by_user_id=?,
      quoted_at=NOW(),
      q_validity=?,
      q_terms=?,
      q_currency=?,
      q_fx_rate=?,
      q_bank_details=?,
      q_header_note=?
    WHERE id=?
    LIMIT 1
  ");
  $up->bind_param('sissssddsi', $quoteRef, $userId, $qValidity, $qTerms, $qCurrency, $qFx, $qBank, $qHeader, $simId);
  $up->execute();

  $evt = $conn->prepare("INSERT INTO marginpricing_simulation_events (marginpricing_simulation_id, simulation_ref, event, actor_user_id, actor_role, from_status, to_status, message, payload_json) VALUES (?,?,?,?,?,?,?,?,?)");
  $ev = 'QUOTED';
  $msg = "Quotation generated";
  $payload = json_encode(['quote_ref'=>$quoteRef,'q_currency'=>$qCurrency,'q_fx_rate'=>$qFx], JSON_UNESCAPED_UNICODE);
  $evt->bind_param('ississsss', $simId, $sim['simulation_ref'], $ev, $userId, $role, $cur, $to, $msg, $payload);
  $evt->execute();

  $conn->commit();
  json_out(['ok'=>true,'quote_ref'=>$quoteRef]);
} catch (Throwable $e) {
  $conn->rollback();
  json_out(['ok'=>false,'error'=>$e->getMessage()], 400);
}
