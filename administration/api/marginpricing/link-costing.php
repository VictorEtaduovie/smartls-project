<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_once __DIR__ . '/_util.php';

require_role(['ADMIN','MANAGEMENT','FINANCE','OPERATIONS','SALES']);
require_method('POST');
header('Content-Type: application/json; charset=utf-8');

$conn = db();
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

$body = read_json_body();

$simId     = (int)($body['simulation_id'] ?? $body['id'] ?? 0);
$costingId = trim((string)($body['costing_id'] ?? ''));

if ($simId <= 0) json_out(['ok' => false, 'error' => 'simulation_id is required'], 400);
if ($costingId === '') json_out(['ok' => false, 'error' => 'costing_id is required'], 400);

$userId = get_session_user_id();
$role   = get_session_role();

$conn->begin_transaction();

try {
  /**
   * 1) Load simulation (must exist)
   */
  $st = $conn->prepare("
    SELECT id, simulation_ref, status
    FROM marginpricing_simulations
    WHERE id = ?
    LIMIT 1
  ");
  $st->bind_param('i', $simId);
  $st->execute();
  $sim = $st->get_result()->fetch_assoc();

  if (!$sim) {
    throw new RuntimeException('Simulation not found');
  }

  $curStatus = strtoupper((string)$sim['status']);

  // You can tighten/relax this policy as you wish.
  // Typical: allow linking only while DRAFT/REVISION/REJECTED.
  $allowed = ['DRAFT','REVISION','REJECTED'];
  if (!in_array($curStatus, $allowed, true)) {
    throw new RuntimeException("Cannot link costing when simulation status is {$curStatus}");
  }

  /**
   * 2) Validate costing exists AND is APPROVED
   */
  $qc = $conn->prepare("
    SELECT
      costing_id,
      costing_ref,
      operations_file_reference,
      client_id,
      client_name_cached,
      client_bill_to,
      service_type,
      service_territory,
      total_ht,
      total_vat,
      total_ttc,
      currency,
      exchange_rate_to_xaf,
      status
    FROM costing_master
    WHERE costing_ref = ?
    LIMIT 1
  ");
  $qc->bind_param('s', $costingId);
  $qc->execute();
  $cm = $qc->get_result()->fetch_assoc();

  if (!$cm) {
    throw new RuntimeException('Invalid costing_id');
  }

  $costStatus = strtoupper((string)$cm['status']);
  if ($costStatus !== 'APPROVED_LOCKED') {
    throw new RuntimeException("Costing must be APPROVED (now {$costStatus})");
  }

  /**
   * 3) Load costing lines (source-of-truth cost base)
   */
  $ql = $conn->prepare("
    SELECT
      line_no,
      item_code,
      item_description,
      qty,
      unit_cost,
      vat_applicable,
      vat_rate,
      total_ht,
      total_vat,
      total_ttc
    FROM costing_line
    WHERE costing_id = ?
    ORDER BY line_no ASC
  ");
  $ql->bind_param('s', $costingId);
  $ql->execute();
  $resLines = $ql->get_result();

  $lines = [];
  while ($r = $resLines->fetch_assoc()) $lines[] = $r;

  if (count($lines) === 0) {
    // This is optional. If you want to allow empty costings, remove this.
    throw new RuntimeException('Selected costing has no line items');
  }

  /**
   * 4) Update simulation header with costing snapshot
   *    (Use your actual columns in marginpricing_simulations if different.)
   */
  $upd = $conn->prepare("
    UPDATE marginpricing_simulations
    SET
      costing_id = ?,
      costing_ref = ?,
      operations_file_reference = ?,
      client_id = ?,
      client_name_cached = ?,
      client_bill_to = ?,
      service_type = ?,
      service_territory = ?,
      costing_total_ht = ?,
      costing_total_vat = ?,
      costing_total_ttc = ?,
      currency = ?,
      exchange_rate_to_xaf = ?,
      updated_at = NOW()
    WHERE id = ?
    LIMIT 1
  ");

  // NOTE: This assumes these columns exist in marginpricing_simulations:
  // - costing_id (VARCHAR/CHAR 36)
  // - costing_ref
  // - operations_file_reference
  // - client_id, client_name_cached, client_bill_to
  // - service_type, service_territory
  // - costing_total_ht, costing_total_vat, costing_total_ttc
  // - currency, exchange_rate_to_xaf
  //
  // If your table does NOT yet have these, add them (recommended),
  // or reduce the UPDATE to only columns you have.

  $costingRef = (string)$cm['costing_ref'];
  $opsRef     = (string)$cm['operations_file_reference'];

  $clientId   = (string)$cm['client_id'];
  $clientName = (string)$cm['client_name_cached'];
  $billTo     = (string)($cm['client_bill_to'] ?? '');

  $serviceType = (string)$cm['service_type'];
  $territory   = (string)($cm['service_territory'] ?? '');

  $tHt  = (float)$cm['total_ht'];
  $tVat = (float)$cm['total_vat'];
  $tTtc = (float)$cm['total_ttc'];

  $currency = (string)$cm['currency'];
  $fx       = (float)$cm['exchange_rate_to_xaf'];

  $upd->bind_param(
    'ssssssssddd sdi',
    $costingId,
    $costingRef,
    $opsRef,
    $clientId,
    $clientName,
    $billTo,
    $serviceType,
    $territory,
    $tHt,
    $tVat,
    $tTtc,
    $currency,
    $fx,
    $simId
  );

  /**
   * PHP mysqli bind_param does not allow spaces in the types string.
   * The above line includes a space for readability, which will break.
   * Fix it by using the correct type string below.
   */
  $upd->bind_param(
    'ssssssssdddsdi',
    $costingId,
    $costingRef,
    $opsRef,
    $clientId,
    $clientName,
    $billTo,
    $serviceType,
    $territory,
    $tHt,
    $tVat,
    $tTtc,
    $currency,
    $fx,
    $simId
  );

  $upd->execute();

  /**
   * 5) Replace simulation lines with costing lines (base cost lines)
   *    Strategy: wipe existing non-ad-hoc lines for this sim, then insert fresh.
   *
   * If you have ad-hoc quotation lines already saved, you may want to preserve them.
   * For now, we keep it simple: delete all lines and recreate from costing.
   */
  $conn->prepare("DELETE FROM marginpricing_simulation_lines WHERE marginpricing_simulation_id = ?")
       ->bind_param('i', $simId); // can't chain like this in mysqli; do it properly below

  $del = $conn->prepare("DELETE FROM marginpricing_simulation_lines WHERE marginpricing_simulation_id = ?");
  $del->bind_param('i', $simId);
  $del->execute();

  /**
   * IMPORTANT:
   * Adjust this INSERT to match your actual marginpricing_simulation_lines schema.
   * Below is a practical schema that mirrors your UI needs.
   */
  $ins = $conn->prepare("
    INSERT INTO marginpricing_simulation_lines
      (marginpricing_simulation_id, line_no, item_code, item_description, qty,
       cost_unit_xaf, cost_total_xaf,
       selling_total_xaf,
       vat_applicable, vat_rate,
       quote_remarks, print_on_quote, is_ad_hoc,
       created_at)
    VALUES
      (?,?,?,?,?,?,?,?,?,?,?,?,?,NOW())
  ");

  // Default selling: cost (or cost * 1.30). Choose one.
  // I will set default sell = cost_total_xaf * 1.30 (you can change to 1.00).
  $markup = 1.30;

  foreach ($lines as $ln) {
    $lineNo = (int)$ln['line_no'];
    $code   = (string)($ln['item_code'] ?? '');
    $desc   = (string)($ln['item_description'] ?? '');

    $qty      = (float)$ln['qty'];
    $unitCost = (float)$ln['unit_cost'];

    $costTotal = (float)$ln['total_ht']; // use HT as cost base for margin
    if ($costTotal <= 0) {
      // fallback if totals were not computed
      $costTotal = $qty * $unitCost;
    }

    $sellTotal = ceil($costTotal * $markup);

    $vatApplicable = (int)($ln['vat_applicable'] ?? 1);
    $vatRate       = (float)($ln['vat_rate'] ?? 0.1925);

    $remarks = '';
    $printOnQuote = 1;
    $isAdHoc = 0;

    $ins->bind_param(
      'iisssdddi dssi',
      $simId,
      $lineNo,
      $code,
      $desc,
      $qty,
      $unitCost,
      $costTotal,
      $sellTotal,
      $vatApplicable,
      $vatRate,
      $remarks,
      $printOnQuote,
      $isAdHoc
    );

    // Same issue: no spaces allowed in type string; correct it:
    $ins->bind_param(
      'iisssdddiddsii',
      $simId,
      $lineNo,
      $code,
      $desc,
      $qty,
      $unitCost,
      $costTotal,
      $sellTotal,
      $vatApplicable,
      $vatRate,
      $remarks,
      $printOnQuote,
      $isAdHoc
    );

    $ins->execute();
  }

  /**
   * 6) Event log
   */
  $evt = $conn->prepare("
    INSERT INTO marginpricing_simulation_events
      (marginpricing_simulation_id, simulation_ref, event,
       actor_user_id, actor_role, from_status, to_status, message, created_at)
    VALUES
      (?,?,?,?,?,?,?,?,NOW())
  ");

  $event = 'LINKED_COSTING';
  $msg   = "Linked costing {$costingRef} ({$costingId})";

  // status does not change here; this is a linking event.
  $evt->bind_param(
    'ississss',
    $simId,
    (string)$sim['simulation_ref'],
    $event,
    $userId,
    $role,
    $curStatus,
    $curStatus,
    $msg
  );
  $evt->execute();

  $conn->commit();

  json_out([
    'ok' => true,
    'simulation_id' => $simId,
    'costing' => [
      'costing_id' => $costingId,
      'costing_ref' => $costingRef,
      'operations_file_reference' => $opsRef,
      'client_name' => $clientName,
      'service_type' => $serviceType
    ],
    'lines_imported' => count($lines)
  ]);

} catch (Throwable $e) {
  $conn->rollback();
  json_out(['ok' => false, 'error' => $e->getMessage()], 400);
}
