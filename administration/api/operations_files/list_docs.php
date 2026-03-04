<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_role(['ADMIN', 'SALES', 'MANAGEMENT', 'OPERATIONS', 'FINANCE']);

header('Content-Type: application/json; charset=utf-8');
mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);

function out(bool $ok, array $extra = [], int $code = 200): void {
  http_response_code($code);
  echo json_encode(array_merge(['ok' => $ok], $extra));
  exit;
}

function require_str($v, string $field): string {
  $s = trim((string)($v ?? ''));
  if ($s === '') out(false, ['error' => "Missing required field: {$field}"], 422);
  return $s;
}

try {
  $ref = require_str($_GET['ref'] ?? null, 'ref');

  $conn = db();
  @$conn->set_charset('utf8mb4');

  // NOTE:
  // We return a "view_url" that points to a public-ish download/view endpoint.
  // If you don’t have one yet, we’ll create it next.
  $sql = "
    SELECT
      doc_uid,
      doc_type,
      doc_ref,
      version_no,
      original_filename,
      stored_filename,
      stored_path,
      mime_type,
      file_size,
      created_at
    FROM document_vault
    WHERE context = 'OPS'
      AND operations_file_reference = ?
    ORDER BY created_at DESC, version_no DESC
  ";

  $st = $conn->prepare($sql);
  $st->bind_param('s', $ref);
  $st->execute();
  $res = $st->get_result();

  $rows = [];
  while ($r = $res->fetch_assoc()) {
    // You should serve files via a controlled endpoint (recommended).
    // For now, create a view endpoint that validates auth + doc_uid.
    $r['view_url'] = "../../api/operations_files/view_doc.php?doc_uid=" . urlencode((string)$r['doc_uid']);
    $rows[] = $r;
  }
  $st->close();

  out(true, ['rows' => $rows]);

} catch (Throwable $e) {
  error_log('list_docs error: ' . $e->getMessage());
  out(false, ['error' => 'Server error'], 500);
}
