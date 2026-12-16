# TP DNS - configure la carte ZeroTier de client1 (Windows 11).
# A lancer dans un PowerShell administrateur.
#   -Mode Dns     : parties 1 à 3, DNS = ns1 puis ns2, saisis à la main
#   -Mode Dhcp    : partie 4, tout est demandé à Kea
#   -Mode Annuler : fin du TP, remet la carte en automatique et retire la règle de pare-feu
param(
    [Parameter(Mandatory)][ValidateRange(0, 254)][int]$X,
    [Parameter(Mandatory)][ValidateSet('Dns', 'Dhcp', 'Annuler')][string]$Mode
)
$ErrorActionPreference = 'Stop'
$regle = 'TP-DNS ping'

$moi = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if (-not $moi.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Ouvre PowerShell avec "Exécuter en tant qu''administrateur", puis relance.' -ForegroundColor Red
    exit 1
}

$utilise = Get-NetIPAddress -AddressFamily IPv4 |
    Where-Object { $_.IPAddress -like "192.168.$X.*" -and $_.InterfaceAlias -notlike 'ZeroTier*' }
if ($utilise -and $Mode -ne 'Annuler') {
    Write-Host "192.168.$X.0/24 est déjà utilisé par la carte $($utilise[0].InterfaceAlias)." -ForegroundColor Red
    exit 1
}

# Seule la carte ZeroTier est modifiée : le Wi-Fi garde sa configuration.
$cartes = @(Get-NetAdapter | Where-Object InterfaceDescription -like 'ZeroTier*')
if ($cartes.Count -ne 1) {
    Write-Host "Une seule carte ZeroTier attendue, $($cartes.Count) trouvée(s). Le PC a-t-il rejoint le réseau ?" -ForegroundColor Red
    exit 1
}
$id = $cartes[0].ifIndex

Get-NetFirewallRule -DisplayName $regle -ErrorAction SilentlyContinue | Remove-NetFirewallRule

if ($Mode -eq 'Dns') {
    Set-DnsClientServerAddress -InterfaceIndex $id -ServerAddresses "192.168.$X.10", "192.168.$X.11"
    Set-DnsClient -InterfaceIndex $id -ConnectionSpecificSuffix "groupe$X.lab"
}
else {
    Set-DnsClientServerAddress -InterfaceIndex $id -ResetServerAddresses
    Set-DnsClient -InterfaceIndex $id -ConnectionSpecificSuffix ''
}

if ($Mode -ne 'Annuler') {
    # Autorise les serveurs du TP, et eux seuls, à pinguer ce PC.
    New-NetFirewallRule -DisplayName $regle -Direction Inbound -Protocol ICMPv4 -IcmpType 8 `
        -RemoteAddress "192.168.$X.0/24" -Action Allow | Out-Null
}

if ($Mode -eq 'Dhcp') {
    Set-NetIPInterface -InterfaceIndex $id -AddressFamily IPv4 -Dhcp Enabled
    ipconfig.exe /renew 'ZeroTier*'
}

Clear-DnsClientCache
Get-NetIPConfiguration -InterfaceIndex $id | Format-List InterfaceAlias, IPv4Address, DNSServer
Write-Host "Mode $Mode appliqué." -ForegroundColor Green
