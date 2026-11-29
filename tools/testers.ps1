# Strata - testers (manos) das builds de teste do repo PRIVADO <voce>/strata-builds.
# Rode pelo testers.bat. Precisa do GitHub CLI logado (o compilar_na_nuvem.bat ja faz isso).
#
# Como funciona:
#  - Uma chave secreta fica so no seu PC (%USERPROFILE%\Strata-testers\key.txt) e no secret
#    STRATA_TESTER_KEY do strata-builds. As builds feitas la so abrem com um codigo de tester.
#  - Cada mano ganha um codigo STRATA-NOME-XXXXXXXX. Codigo novo NAO precisa de build nova.
#  - Remover um mano poe o nome dele em STRATA_TESTER_REVOKED: vale a partir da proxima build.
#  - Sem servidor: o Strata confere o codigo sozinho, offline.
#  - Os codigos ficam em %USERPROFILE%\Strata-testers\testers.txt, FORA da pasta do Strata,
#    entao nunca vao para o GitHub.

$ErrorActionPreference = "Continue"
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$dir = Join-Path $env:USERPROFILE "Strata-testers"
$keyFile = Join-Path $dir "key.txt"
$listFile = Join-Path $dir "testers.txt"
New-Item -ItemType Directory -Force $dir | Out-Null
# Nomes antigos (chave.txt / manos.txt) passam para os novos.
if ((Test-Path (Join-Path $dir "chave.txt")) -and -not (Test-Path $keyFile)) { Rename-Item (Join-Path $dir "chave.txt") "key.txt" }
if ((Test-Path (Join-Path $dir "manos.txt")) -and -not (Test-Path $listFile)) { Rename-Item (Join-Path $dir "manos.txt") "testers.txt" }

# Mesma conta que src-tauri/src/testers.rs (HMAC-SHA256, 40 bits, base32 sem I/L/O/U).
function Get-Sig([string]$key, [string]$name) {
    $h = New-Object System.Security.Cryptography.HMACSHA256 (, [Text.Encoding]::UTF8.GetBytes($key))
    $d = $h.ComputeHash([Text.Encoding]::UTF8.GetBytes("strata-tester:$name"))
    [UInt64]$n = 0
    for ($i = 0; $i -lt 5; $i++) { $n = ($n -shl 8) -bor [UInt64]$d[$i] }
    $abc = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
    $s = ""
    for ($i = 7; $i -ge 0; $i--) { $s += $abc[[int](($n -shr ($i * 5)) -band 31)] }
    return $s
}

# Confere que a conta bate com a do Strata antes de fazer qualquer coisa.
if ((Get-Sig "test-key" "JOAO") -ne "A8FHQJRR") {
    Write-Host "ERRO: a conta do codigo nao bate com a do Strata. Nada foi feito." -ForegroundColor Red
    exit 1
}

function Clean-Name([string]$n) {
    $n = $n.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
    $n = ($n.ToUpper() -replace '[^A-Z0-9]', '')
    if ($n.Length -gt 24) { $n = $n.Substring(0, 24) }
    return $n
}

$me = (gh api user -q .login)
if (-not $me) { Write-Host "Faca login no GitHub CLI primeiro (rode o compilar_na_nuvem.bat uma vez)." -ForegroundColor Red; exit 1 }
$repo = "$me/strata-builds"
gh repo view $repo *> $null
if ($LASTEXITCODE -ne 0) { Write-Host "O repo $repo ainda nao existe. Rode o compilar_na_nuvem.bat uma vez." -ForegroundColor Red; exit 1 }

function Ensure-Key {
    if (Test-Path $keyFile) { return (Get-Content $keyFile -Raw).Trim() }
    $b = New-Object byte[] 24
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    $k = -join ($b | ForEach-Object { $_.ToString("x2") })
    Set-Content -Path $keyFile -Value $k -NoNewline
    gh secret set STRATA_TESTER_KEY -R $repo --body $k
    gh label create test-build -R $repo --color 5B6CFF --description "Bug found in a test build" --force *> $null
    Write-Host "Chave criada e salva no strata-builds. A PROXIMA build ja pede codigo." -ForegroundColor Yellow
    return $k
}

function Read-List {
    if (-not (Test-Path $listFile)) { return @() }
    return @(Get-Content $listFile | Where-Object { $_ -match ';' } | ForEach-Object {
        $p = $_.Split(';'); [pscustomobject]@{ Nome = $p[0]; GitHub = $p[1]; Codigo = $p[2]; Data = $p[3]; Ativo = ($p.Count -lt 5 -or $p[4] -ne "removido") }
    })
}

function Save-List($list) {
    $list | ForEach-Object { "{0};{1};{2};{3};{4}" -f $_.Nome, $_.GitHub, $_.Codigo, $_.Data, ($(if ($_.Ativo) { "ativo" } else { "removido" })) } | Set-Content $listFile
}

function Update-Revoked($list) {
    $names = ($list | Where-Object { -not $_.Ativo } | ForEach-Object { $_.Nome }) -join ","
    if ($names) { gh variable set STRATA_TESTER_REVOKED -R $repo --body $names } else { gh variable delete STRATA_TESTER_REVOKED -R $repo *> $null }
}

function Add-Mano {
    $key = Ensure-Key
    $name = Clean-Name (Read-Host "Nome do mano (so letras e numeros, ex: Joao)")
    if (-not $name) { Write-Host "Nome vazio." -ForegroundColor Red; return }
    $list = Read-List
    if ($list | Where-Object { $_.Nome -eq $name -and $_.Ativo }) { Write-Host "$name ja e tester. Use a opcao 2 para ver o codigo." -ForegroundColor Yellow; return }
    if ($list | Where-Object { $_.Nome -eq $name -and -not $_.Ativo }) { Write-Host "$name foi removido antes. Use outro nome (ex: ${name}2)." -ForegroundColor Yellow; return }
    $gh = (Read-Host "Usuario do GitHub dele (Enter = nao convidar agora)").Trim().TrimStart('@')
    $code = "STRATA-$name-" + (Get-Sig $key $name)
    $list += [pscustomobject]@{ Nome = $name; GitHub = $gh; Codigo = $code; Data = (Get-Date -Format "yyyy-MM-dd"); Ativo = $true }
    Save-List $list
    if ($gh) {
        gh api -X PUT "repos/$repo/collaborators/$gh" -f permission=pull *> $null
        if ($LASTEXITCODE -eq 0) { Write-Host "Convite enviado para @$gh (ele aceita pelo e-mail ou em github.com/$repo/invitations)." -ForegroundColor Green }
        else { Write-Host "Nao deu para convidar @$gh (confere o nome de usuario)." -ForegroundColor Red }
        # Strata Engine (repo strata-motor), se ja existir: os manos baixam o motor de la.
        gh repo view "$me/strata-motor" *> $null
        if ($LASTEXITCODE -eq 0) {
            gh api -X PUT "repos/$me/strata-motor/collaborators/$gh" -f permission=pull *> $null
            if ($LASTEXITCODE -eq 0) { Write-Host "Convidado tambem no strata-motor (Strata Engine)." -ForegroundColor Green }
        }
    }
    try { Set-Clipboard -Value $code } catch { }
    Write-Host ""
    Write-Host "Codigo do $name (ja copiado):  $code" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Mensagem para mandar:" -ForegroundColor DarkGray
    Write-Host "  Baixa a build mais nova em https://github.com/$repo/releases"
    Write-Host "  Abre o Strata e digita o codigo: $code"
    Write-Host "  Achou bug? Clica em 'Relatar um bug' em cima e arrasta o arquivo que aparece."
}

function Show-List {
    $list = Read-List
    if (-not $list) { Write-Host "Nenhum mano ainda."; return }
    $list | Format-Table Nome, GitHub, Codigo, Data, Ativo -AutoSize
}

function Remove-Mano {
    $name = Clean-Name (Read-Host "Nome do mano para remover")
    $list = Read-List
    $m = $list | Where-Object { $_.Nome -eq $name -and $_.Ativo }
    if (-not $m) { Write-Host "Nao achei $name." -ForegroundColor Red; return }
    $m.Ativo = $false
    Save-List $list
    Update-Revoked $list
    if ($m.GitHub) {
        gh api -X DELETE "repos/$repo/collaborators/$($m.GitHub)" *> $null
        gh api -X DELETE "repos/$me/strata-motor/collaborators/$($m.GitHub)" *> $null
    }
    Write-Host "$name removido. O codigo dele para de funcionar na PROXIMA build (rode o compilar_na_nuvem.bat)." -ForegroundColor Yellow
}

while ($true) {
    Write-Host ""
    Write-Host "=== Strata - testers ($repo) ===" -ForegroundColor White
    Write-Host " 1  Adicionar mano (cria o codigo e convida no GitHub)"
    Write-Host " 2  Ver manos e codigos"
    Write-Host " 3  Remover mano"
    Write-Host " 0  Sair"
    switch (Read-Host "Escolha") {
        "1" { Add-Mano }
        "2" { Show-List }
        "3" { Remove-Mano }
        "0" { exit 0 }
    }
}
