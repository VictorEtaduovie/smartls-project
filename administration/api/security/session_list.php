<?php

declare(strict_types=1);



require_once __DIR__ . '/../../includes/init.php';

require_once __DIR__ . '/../../includes/role_guard.php';

require_role(['ADMIN']);



header('Content-Type: application/json; charset=utf-8');

$conn = db();



// Clean up old sessions (garbage collection - older than 24h)

$conn->query("DELETE FROM active_sessions WHERE last_activity < (NOW() - INTERVAL 24 HOUR)");



$sql = "

    SELECT 

        s.session_id, s.ip_address, s.user_agent, s.login_time, s.last_activity,

        u.username, em.full_name, em.department, em.employee_id

    FROM active_sessions s

    JOIN user_auth u ON u.user_id = s.user_id

    JOIN employee_master em ON em.employee_id = u.employee_id

    ORDER BY s.last_activity DESC

";



$res = $conn->query($sql);

$rows = [];



while ($r = $res->fetch_assoc()) {

    // Determine "Active" vs "Idle" (e.g., 15 mins inactive = idle)

    $lastAct = strtotime($r['last_activity']);

    $minsAgo = (time() - $lastAct) / 60;

    $status = ($minsAgo < 15) ? 'ACTIVE' : 'IDLE';



    // Flag Remote

    $isRemote = (strpos($r['ip_address'], '192.168.') === false && $r['ip_address'] !== '127.0.0.1');



    $rows[] = [

        'session_id' => $r['session_id'], // In prod, maybe mask this

        'user' => $r['full_name'],

        'id' => $r['employee_id'],

        'dept' => $r['department'],

        'ip' => $r['ip_address'],

        'login' => $r['login_time'],

        'last_active' => $r['last_activity'],

        'status' => $status,

        'is_remote' => $isRemote,

        'device' => $r['user_agent'] // Simplified for now

    ];

}



echo json_encode(['ok' => true, 'rows' => $rows]);