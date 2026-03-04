<?php
declare(strict_types=1);

require_once __DIR__ . '/../../includes/init.php';
require_once __DIR__ . '/../../includes/role_guard.php';
require_role(['ADMIN', 'FINANCE', 'MANAGEMENT', 'OPERATIONS']);

header('Content-Type: application/json; charset=utf-8');

function respond(int $code, array $payload): void {
    http_response_code($code);
    echo json_encode($payload, JSON_UNESCAPED_SLASHES);
    exit;
}

function norm_str(?string $s): string {
    return trim((string)$s);
}

function is_auto_id(string $clientId): bool {
    $u = strtoupper(trim($clientId));
    return ($u === '' || $u === 'SLAS-CL-AUTO' || $u === 'SLAS-CL-NEW' || str_ends_with($u, '-NEW'));
}

function validate_email(string $email): bool {
    return (bool)filter_var($email, FILTER_VALIDATE_EMAIL);
}

function generate_next_client_id(mysqli $conn): string {
    $prefix = 'SLAS-CL-';
    $minSeed = 1301;

    $sql = "SELECT client_id FROM client_master 
            WHERE client_id LIKE CONCAT(?, '%') 
            ORDER BY client_id DESC LIMIT 1 FOR UPDATE";
    $stmt = $conn->prepare($sql);
    if (!$stmt) throw new RuntimeException("Prepare failed: ".$conn->error);
    $stmt->bind_param('s', $prefix);
    $stmt->execute();
    $row = $stmt->get_result()->fetch_assoc();
    $stmt->close();

    $nextNum = $minSeed;
    if ($row && isset($row['client_id'])) {
        $last = (string)$row['client_id'];
        $numPart = substr($last, strlen($prefix));
        $numPart = preg_replace('/\D+/', '', $numPart);
        if ($numPart !== '' && ctype_digit($numPart)) {
            $nextNum = max((int)$numPart + 1, $minSeed);
        }
    }
    return $prefix . str_pad((string)$nextNum, 7, '0', STR_PAD_LEFT);
}

function validate_upload(array $file): array {
    if (!isset($file['error']) || is_array($file['error'])) return [false, 'Invalid upload payload.'];
    if ($file['error'] !== UPLOAD_ERR_OK) return [false, 'File upload error code: '.$file['error']];

    $maxBytes = 10 * 1024 * 1024; // 10MB per file
    if (($file['size'] ?? 0) > $maxBytes) return [false, 'File too large. Max 10MB.'];

    $tmp = (string)$file['tmp_name'];
    $finfo = new finfo(FILEINFO_MIME_TYPE);
    $mime  = $finfo->file($tmp) ?: '';

    $allowed = [
        'application/pdf' => 'pdf',
        'image/jpeg'      => 'jpg',
        'image/png'       => 'png',
    ];

    if (!isset($allowed[$mime])) return [false, 'Unsupported file type. Allowed: PDF, JPG, PNG.'];

    return [true, $allowed[$mime]];
}

$conn = db();
$conn->set_charset('utf8mb4');

try {
    if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
        respond(405, ['success' => false, 'error' => 'Method not allowed']);
    }

    // --- 1. Inputs ---
    $client_id          = norm_str($_POST['client_id'] ?? '');
    $client_name        = norm_str($_POST['client_name'] ?? '');
    $client_type        = norm_str($_POST['client_type'] ?? 'BOTH');
    $contact_person     = norm_str($_POST['contact_person'] ?? '');
    $contact_email      = norm_str($_POST['contact_email'] ?? '');
    $contact_phone      = norm_str($_POST['contact_phone'] ?? '');
    $niu                = norm_str($_POST['niu'] ?? '');
    $rccm               = norm_str($_POST['rccm'] ?? '');
    $address            = norm_str($_POST['address'] ?? '');
    $country            = norm_str($_POST['country'] ?? 'Cameroon');
    $status             = norm_str($_POST['status'] ?? 'ACTIVE');
    $payment_terms_days = norm_str($_POST['payment_terms_days'] ?? '30');
    $credit_limit       = norm_str($_POST['credit_limit'] ?? '');

    // Parse Document Queue (JSON)
    $docsMetaRaw = $_POST['docs_meta'] ?? '[]';
    $docsQueue   = json_decode($docsMetaRaw, true);
    if (!is_array($docsQueue)) $docsQueue = [];

    // Validations
    if ($client_name === '' || $contact_person === '' || $contact_phone === '' || $contact_email === '' || $niu === '' || $address === '') {
        respond(422, ['success' => false, 'error' => 'Missing required fields.']);
    }
    if (!validate_email($contact_email)) {
        respond(422, ['success' => false, 'error' => 'Invalid email format.']);
    }

    $validTypes = ['SHIPPER','CONSIGNEE','BOTH','BUSINESS_PARTNER'];
    $client_type = strtoupper($client_type);
    if (!in_array($client_type, $validTypes, true)) $client_type = 'BOTH';

    $payment_terms_int = ($payment_terms_days === '') ? 30 : (int)$payment_terms_days;
    $credit_limit_val = ($credit_limit !== '' && is_numeric($credit_limit)) ? (float)$credit_limit : null;

    // --- 2. Transaction Start ---
    $conn->begin_transaction();

    $isNew = is_auto_id($client_id);
    if ($isNew) {
        $client_id = generate_next_client_id($conn);
    } else {
        if (!preg_match('/^SLAS-CL-\d{7}$/', $client_id)) {
            respond(422, ['success' => false, 'error' => 'Invalid client_id format.']);
        }
    }

    // --- 3. Upsert Client ---
    $sql = "INSERT INTO client_master (
              client_id, client_name, client_type,
              contact_person, contact_email, contact_phone,
              niu, rccm, address, country,
              payment_terms_days, credit_limit,
              status, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, NULLIF(?, ''), ?, ?, ?, NULLIF(?, ''), ?, CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP())
            ON DUPLICATE KEY UPDATE
              client_name = VALUES(client_name),
              client_type = VALUES(client_type),
              contact_person = VALUES(contact_person),
              contact_email = VALUES(contact_email),
              contact_phone = VALUES(contact_phone),
              niu = VALUES(niu),
              rccm = VALUES(rccm),
              address = VALUES(address),
              country = VALUES(country),
              payment_terms_days = VALUES(payment_terms_days),
              credit_limit = VALUES(credit_limit),
              status = VALUES(status),
              updated_at = CURRENT_TIMESTAMP()";

    $stmt = $conn->prepare($sql);
    if (!$stmt) throw new RuntimeException("Prepare failed: " . $conn->error);

    $credit_limit_bind = ($credit_limit_val === null) ? '' : (string)$credit_limit_val;
    
    $stmt->bind_param("ssssssssssiss", 
        $client_id, $client_name, $client_type, 
        $contact_person, $contact_email, $contact_phone, 
        $niu, $rccm, $address, $country, 
        $payment_terms_int, $credit_limit_bind, $status
    );

    if (!$stmt->execute()) throw new RuntimeException("Client upsert failed: " . $stmt->error);
    $stmt->close();

    // --- 4. Process Documents ---
    $uploadErrors = [];
    $successCount = 0;
    $attemptCount = count($docsQueue);

    foreach ($docsQueue as $idx => $meta) {
        $type = norm_str($meta['type'] ?? '');
        $mode = strtoupper(norm_str($meta['mode'] ?? 'DIGITAL'));
        $ref  = norm_str($meta['ref'] ?? '');
        $customName = norm_str($meta['custom_name'] ?? '');

        // Use custom name if "OTHER", otherwise use the dropdown type
        $finalDocType = ($type === 'OTHER' && $customName !== '') ? $customName : $type;
        if ($finalDocType === '') $finalDocType = 'Uncategorized';

        $file_path = null;
        $archive_ref = null;
        $isSuccess = false;

        if ($mode === 'DIGITAL') {
            $fileKey = "doc_file_{$idx}";
            if (isset($_FILES[$fileKey]) && is_array($_FILES[$fileKey])) {
                [$ok, $extOrErr] = validate_upload($_FILES[$fileKey]);
                if (!$ok) {
                    $uploadErrors[] = "Doc #".($idx+1)." ($finalDocType): $extOrErr";
                    continue;
                }

                $ext = $extOrErr;
                $baseDir = __DIR__ . '/../../uploads/client_docs/' . $client_id;
                if (!is_dir($baseDir) && !mkdir($baseDir, 0755, true)) {
                    throw new RuntimeException("Failed to create upload dir.");
                }

                $safeName = preg_replace('/[^A-Za-z0-9_\-]+/', '_', $finalDocType);
                $uniq = bin2hex(random_bytes(6));
                $filename = $safeName . '_' . $uniq . '.' . $ext;
                $absPath = $baseDir . '/' . $filename;

                if (move_uploaded_file($_FILES[$fileKey]['tmp_name'], $absPath)) {
                    $file_path = '/smart-logistics/administration/uploads/client_docs/' . $client_id . '/' . $filename;
                    $isSuccess = true;
                } else {
                    $uploadErrors[] = "Doc #".($idx+1).": Move failed.";
                }
            } else {
                $uploadErrors[] = "Doc #".($idx+1).": File missing.";
            }
        } else {
            // PHYSICAL
            if ($ref !== '') {
                $archive_ref = $ref;
                $isSuccess = true;
            } else {
                $uploadErrors[] = "Doc #".($idx+1).": Missing archive reference.";
            }
        }

        if ($isSuccess) {
            $sqlDoc = "INSERT INTO client_documents (client_id, document_type, storage_mode, file_path, archive_ref, uploaded_at) VALUES (?, ?, ?, ?, ?, CURRENT_TIMESTAMP())";
            $stmtD = $conn->prepare($sqlDoc);
            $stmtD->bind_param("sssss", $client_id, $finalDocType, $mode, $file_path, $archive_ref);
            if ($stmtD->execute()) {
                $successCount++;
            } else {
                $uploadErrors[] = "Doc #".($idx+1).": Database error.";
            }
            $stmtD->close();
        }
    }

    // --- 5. Rollback Logic ---
    // If attempts were made but 0 succeeded -> Rollback entirely
    if ($attemptCount > 0 && $successCount === 0) {
        $conn->rollback();
        respond(422, [
            'success' => false, 
            'error' => 'All document uploads failed. At least one valid document is required.',
            'details' => $uploadErrors
        ]);
    }

    $conn->commit();

    respond(200, [
        'success'   => true,
        'client_id' => $client_id,
        'created'   => $isNew,
        'warnings'  => $uploadErrors,
        'doc_count' => $successCount
    ]);

} catch (Throwable $e) {
    if ($conn && $conn->errno === 0) { /* ignore */ }
    if ($conn) try { $conn->rollback(); } catch (Throwable $_) {}
    respond(500, ['success' => false, 'error' => $e->getMessage()]);
}