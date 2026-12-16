# TP DNS - tests depuis client1 (Windows 11). Ne modifie rien sur le PC.
# Exemple : .\tests-client.ps1 -X 5 -Partie 1
param(
    [Parameter(Mandatory)][ValidateRange(0, 254)][int]$X,
    [Parameter(Mandatory)][ValidateSet('0', '1', '2', '3', '4', '5', '5panne', '6')][string]$Partie,
    [string]$Reseau = "192.168.$X",
    [string]$NomCache = 'www.debian.org',
    [int]$PortNoVNC = 6080
)

$domaine = "groupe$X.lab"
$ns1 = "$Reseau.10"; $ns2 = "$Reseau.11"; $dhcp = "$Reseau.5"; $web = "$Reseau.20"
$script:echecs = 0

function Show-Titre($texte) { Write-Host "`n=== $texte ===" -ForegroundColor Cyan }

function Write-Verdict([bool]$ok, $texte) {
    if ($ok) { Write-Host "[OK]    $texte" -ForegroundColor Green }
    else { Write-Host "[ECHEC] $texte" -ForegroundColor Red; $script:echecs++ }
}

# Lance dig dans Ubuntu (WSL), affiche la commande et sa sortie, puis renvoie le texte.
function Invoke-Dig([string[]]$Arguments) {
    Write-Host "`n> dig $($Arguments -join ' ')" -ForegroundColor Yellow
    $sortie = (wsl.exe -d Ubuntu --exec dig '+time=3' '+tries=1' @Arguments | Out-String).Trim()
    Write-Host $sortie
    $sortie
}

function Test-Ping($cible) {
    Write-Host "`n> ping -n 2 $cible" -ForegroundColor Yellow
    $sortie = (ping.exe -n 2 $cible | Out-String).Trim()
    Write-Host $sortie
    $sortie -match 'TTL='
}

function Test-Port($cible, $port) {
    $client = New-Object Net.Sockets.TcpClient
    try { $client.ConnectAsync($cible, $port).Wait(4000) -and $client.Connected }
    catch { $false }
    finally { $client.Dispose() }
}

function Get-Serial($serveur) {
    $soa = Invoke-Dig @("@$serveur", $domaine, 'SOA', '+short')
    if ($soa -match '^\S+ \S+ (\d+) ') { $Matches[1] }
}

$dossier = Join-Path $PSScriptRoot 'resultats'
New-Item -ItemType Directory -Force $dossier | Out-Null
$journal = Join-Path $dossier ("partie-{0}_{1:yyyy-MM-dd_HH-mm-ss}.txt" -f $Partie, (Get-Date))
Start-Transcript -Path $journal | Out-Null

try {
    switch ($Partie) {
        '0' {
            Show-Titre 'Partie 0 : liaison avec les serveurs'
            foreach ($m in @(@('ns1', $ns1), @('ns2', $ns2), @('dhcp', $dhcp), @('srv-web', $web))) {
                Write-Verdict (Test-Ping $m[1]) "$($m[0]) ($($m[1])) répond au ping"
            }
        }
        '1' {
            Show-Titre 'Partie 1 : cache récursif'
            $temps = foreach ($i in 1, 2) {
                $r = Invoke-Dig @("@$ns1", $NomCache, 'A')
                Write-Verdict ($r -match 'status: NOERROR' -and $r -match 'ANSWER: [1-9]') "Requête $i : ns1 résout $NomCache"
                if ($r -match 'Query time: (\d+) msec') { [int]$Matches[1] }
            }
            if (@($temps).Count -eq 2) {
                Write-Host "`nQuery time : 1re = $($temps[0]) ms, 2e = $($temps[1]) ms"
                Write-Verdict ($temps[1] -lt $temps[0]) 'La 2e réponse est plus rapide (cache)'
                if ($temps[1] -ge $temps[0]) { Write-Host 'Nom sans doute déjà en cache : relancer avec -NomCache et un autre site.' }
            }
        }
        '2' {
            Show-Titre 'Partie 2 : zone directe'
            Write-Verdict ((Invoke-Dig @("@$ns1", $domaine, 'SOA')) -match 'flags:[^;]* aa') 'SOA : ns1 fait autorité (flag aa)'
            foreach ($type in 'NS', 'MX', 'TXT') {
                Write-Verdict ((Invoke-Dig @("@$ns1", $domaine, $type)) -match 'ANSWER: [1-9]') "Enregistrement $type présent"
            }
            foreach ($m in @(@('ns1', $ns1), @('ns2', $ns2), @('dhcp', $dhcp), @('srv-web', $web))) {
                $r = Invoke-Dig @("@$ns1", "$($m[0]).$domaine", 'A', '+short')
                Write-Verdict ($r -eq $m[1]) "A : $($m[0]).$domaine -> $($m[1])"
            }
            foreach ($alias in 'ssh', 'novnc') {
                $r = Invoke-Dig @("@$ns1", "$alias.$domaine", 'CNAME', '+short')
                Write-Verdict ($r -eq "srv-web.$domaine.") "CNAME : $alias -> srv-web"
            }
            Show-Titre 'Connexion par nom, avec le DNS de Windows'
            Write-Verdict (Test-Port "ssh.$domaine" 22) "SSH joignable : ssh utilisateur@ssh.$domaine"
            Write-Verdict (Test-Port "novnc.$domaine" $PortNoVNC) "noVNC joignable : http://novnc.${domaine}:$PortNoVNC/vnc.html"
            Write-Host "Si seuls ces deux tests échouent : lancer config-client.ps1 -X $X -Mode Dns"
        }
        '3' {
            Show-Titre 'Partie 3 : zone inverse'
            foreach ($m in @(@('ns1', $ns1), @('ns2', $ns2), @('dhcp', $dhcp), @('srv-web', $web))) {
                $r = Invoke-Dig @("@$ns1", '-x', $m[1], '+short')
                Write-Verdict ($r -eq "$($m[0]).$domaine.") "PTR : $($m[1]) -> $($m[0]).$domaine"
            }
        }
        '4' {
            Show-Titre 'Partie 4 : configuration reçue de Kea'
            $carte = Get-NetAdapter | Where-Object InterfaceDescription -like 'ZeroTier*' | Select-Object -First 1
            if (-not $carte) { Write-Verdict $false 'Carte ZeroTier active'; break }
            $c = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "InterfaceIndex=$($carte.ifIndex)"
            $c | Format-List Description, DHCPEnabled, DHCPServer, IPAddress, DNSServerSearchOrder, DNSDomain, DHCPLeaseObtained, DHCPLeaseExpires | Out-String | Write-Host
            Write-Verdict ($c.DHCPEnabled -and $c.DHCPServer -eq $dhcp) "Bail fourni par Kea ($dhcp)"
            Write-Verdict (($c.DNSServerSearchOrder -join ',') -eq "$ns1,$ns2") "DNS reçus : $ns1 et $ns2"
            Write-Verdict ($c.DNSDomain -eq $domaine) "domain-name reçu : $domaine"
            Write-Verdict (Test-Ping 'srv-web') 'ping srv-web (nom court)'
        }
        '5' {
            Show-Titre 'Partie 5 : secondaire et propagation'
            $s1 = Get-Serial $ns1; $s2 = Get-Serial $ns2
            Write-Host "`nSerial ns1 = $s1, serial ns2 = $s2"
            Write-Verdict ($s1 -and $s1 -eq $s2) 'ns1 et ns2 ont le même serial'
            Show-Titre 'AXFR depuis le client : doit être refusé'
            foreach ($s in $ns1, $ns2) {
                Write-Verdict ((Invoke-Dig @("@$s", $domaine, 'AXFR')) -match 'Transfer failed') "AXFR refusé par $s"
            }
        }
        '5panne' {
            Show-Titre 'Partie 5 : ns1 arrêté'
            Write-Verdict ((Invoke-Dig @("@$ns1", "srv-web.$domaine", 'A')) -notmatch 'status:') 'ns1 ne répond plus'
            Write-Verdict ((Invoke-Dig @("@$ns2", "srv-web.$domaine", 'A', '+short')) -eq $web) 'ns2 répond à sa place'
            ipconfig.exe /flushdns | Out-Null
            Write-Verdict (Test-Ping "srv-web.$domaine") 'Windows résout toujours le nom'
        }
        '6' {
            Show-Titre 'Partie 6 : sécurisation'
            foreach ($s in $ns1, $ns2) {
                Write-Verdict ((Invoke-Dig @("@$s", $domaine, 'AXFR')) -match 'Transfer failed') "AXFR sans clé TSIG refusé par $s"
                $v = Invoke-Dig @("@$s", 'version.bind', 'TXT', 'CH')
                Write-Verdict ($v -match 'status:' -and $v -notmatch 'TXT\s+"[^"]*\d+\.\d+') "Version de BIND masquée sur $s"
                Write-Verdict ((Invoke-Dig @("@$s", $domaine, 'SOA', '+short')) -match '^\S+ \S+ \d+ ') "Port 53 UDP ouvert au LAN sur $s"
                Write-Verdict ((Invoke-Dig @("@$s", $domaine, 'SOA', '+short', '+tcp')) -match '^\S+ \S+ \d+ ') "Port 53 TCP ouvert au LAN sur $s"
            }
        }
    }
    Write-Host "`nBilan : $script:echecs échec(s)"
}
finally {
    Stop-Transcript | Out-Null
    Write-Host "Résultats enregistrés : $journal"
}
exit $script:echecs
