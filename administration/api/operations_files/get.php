<?php
declare(strict_types=1);
require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_role(['ADMIN', 'SALES', 'MANAGEMENT', 'OPERATIONS', 'FINANCE']);

header('Content-Type: application/json; charset=utf-8');
$conn = db();
$ref = trim((string)($_GET['ref'] ?? ''));

if ($ref === '') {
    http_response_code(400);
    echo json_encode(['ok' => false, 'error' => 'Missing ref']);
    exit;
}

// 1. Fetch Master Record (Unchanged)
$sql = "SELECT m.*, c.client_name FROM operations_file_master m LEFT JOIN client_master c ON c.client_id = m.client_id WHERE m.operations_file_reference = ? LIMIT 1";
$stmt = $conn->prepare($sql);
$stmt->bind_param('s', $ref);
$stmt->execute();
$row = $stmt->get_result()->fetch_assoc();

if (!$row) {
    http_response_code(404);
    echo json_encode(['ok' => false, 'error' => 'Record not found']);
    exit;
}

$details = [];
if (!empty($row['details_json'])) {
    $decoded = json_decode((string)$row['details_json'], true);
    if (is_array($decoded)) $details = $decoded;
}

// 2. Fetch Documents (ALL VERSIONS - UPDATED)
$docs = [];
// Removed the inner join on MAX(id) to allow all history
$sqlDocs = "
    SELECT doc_uid, original_filename, stored_path, mime_type, created_at, version_no
    FROM document_vault
    WHERE operations_file_reference = ?
    ORDER BY doc_uid ASC, version_no DESC
";
$stmtD = $conn->prepare($sqlDocs);
$stmtD->bind_param('s', $ref);
$stmtD->execute();
$resD = $stmtD->get_result();

while ($d = $resD->fetch_assoc()) {
    $docs[] = [
        'id' => $d['doc_uid'],
        'name' => $d['original_filename'],
        'url' => $d['stored_path'],
        'type' => $d['mime_type'],
        'date' => $d['created_at'],
        'version' => (int)$d['version_no']
    ];
}

echo json_encode([
    'ok' => true,
    'record' => [
        'ref' => $row['operations_file_reference'],
        'client_id' => $row['client_id'],
        'client_name' => $row['client_name'],
        'service_type' => $row['service_type'],
        'service_territory' => $row['service_territory'],
        'operations_status' => $row['operations_status'],
        'opportunity_id' => $row['opportunity_id'],
        'commodity' => $row['commodity'],
        'gross_weight' => $row['gross_weight'],
        'weight_unit' => $row['weight_unit'],
        'package_count' => $row['package_count'],
        'expected_delivery_time' => $row['expected_delivery_time'],
        'details' => $details,
        'documents' => $docs
    ]
]);
?>