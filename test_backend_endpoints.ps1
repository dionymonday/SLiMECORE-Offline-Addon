$asm = [System.Reflection.Assembly]::LoadFrom('F:\Slime core core files\SLIMECORE Playtest\SLiMECORE_Backend.exe')
$type = $asm.GetType('SLiMECORE_Backend')
$method = $type.GetMethods([System.Reflection.BindingFlags]'Public,Static') | Where-Object { $_.Name -eq 'ProcessEndpoint' -and $_.GetParameters().Count -eq 3 } | Select-Object -First 1

$urls = @(
    '/v1/public/misc/time',
    '/liveconfig',
    '/v3/oauth/platforms/device/token',
    '/v3/public/users/me',
    '/cloudsave/v1/namespaces/stagingtrunk/users/00000000000000000000000000000001/records/challenges',
    '/cloudsave/v1/namespaces/stagingtrunk/records/customgame',
    '/v1/public/namespaces/stagingtrunk/challenges',
    '/public/namespaces/stagingtrunk/users/00000000000000000000000000000001/entitlements',
    '/v1/admin/namespaces/stagingtrunk/inventories',
    '/public/namespaces/stagingtrunk/users/00000000000000000000000000000001/wallets/USB',
    '/public/namespaces/stagingtrunk/seasons/current',
    '/matchmaking/v1/namespaces/stagingtrunk/match-tickets',
    '/session/v1/public/namespaces/stagingtrunk/party',
    '/unknown/endpoint/test'
)

foreach ($u in $urls) {
    $statusBox = [int]0
    $params = [object[]]@($u, 'GET', $statusBox)
    $resp = $method.Invoke($null, $params)
    $status = $params[2]
    Write-Output "[$status] $u"
    Write-Output "  -> $resp"
}
