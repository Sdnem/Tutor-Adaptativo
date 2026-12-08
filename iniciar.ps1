<#
.SYNOPSIS
  Prepara o ambiente do tutor: Docker, Oracle e venv.

.EXAMPLE
  .\iniciar.ps1          # sobe tudo e ativa o venv neste terminal
  .\iniciar.ps1 -Parar   # para o Oracle (libera a RAM)
#>
param(
    [switch]$Parar
)

$Container = 'oracle-tutor'
$TimeoutDb = 300          # segundos de espera pelo banco
$Raiz      = $PSScriptRoot

function Passo($texto) { Write-Host "`n==> $texto" -ForegroundColor Cyan }
function Ok($texto)    { Write-Host "    OK: $texto" -ForegroundColor Green }

# ---------------------------------------------------------------- -Parar
if ($Parar) {
    Passo "Parando o container $Container"
    docker stop $Container | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Não consegui parar o container $Container." }
    Ok "Oracle parado, RAM liberada."
    return
}

# ------------------------------------------------------- 1. Chave de API
# Se esta variável existir, o SDK usa a chave em vez do login do Pro.
Passo "Conferindo ANTHROPIC_API_KEY"
$escopos = @('Process', 'User', 'Machine') |
    Where-Object { [Environment]::GetEnvironmentVariable('ANTHROPIC_API_KEY', $_) }
if ($escopos) {
    Remove-Item Env:ANTHROPIC_API_KEY -ErrorAction SilentlyContinue
    Write-Warning ("ANTHROPIC_API_KEY está definida em: $($escopos -join ', '). " +
        "Removi só deste terminal. Para remover de vez (escopo User): " +
        "[Environment]::SetEnvironmentVariable('ANTHROPIC_API_KEY', `$null, 'User')")
} else {
    Ok "não definida (o uso sai da cota do Pro)"
}

# ------------------------------------------------------------- 2. Docker
Passo "Conferindo o Docker"
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Comando 'docker' não encontrado. O Docker Desktop está instalado?"
}
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    $exe = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
    if (-not (Test-Path $exe)) { throw "Docker Desktop não encontrado em $exe." }
    Write-Host "    Iniciando o Docker Desktop..."
    Start-Process $exe
    $limite = (Get-Date).AddSeconds(120)
    do {
        Start-Sleep -Seconds 3
        docker info *> $null
    } until ($LASTEXITCODE -eq 0 -or (Get-Date) -gt $limite)
    if ($LASTEXITCODE -ne 0) { throw "O Docker não respondeu em 120 s." }
}
Ok "Docker respondendo"

# ---------------------------------------------------------- 3. Container
Passo "Subindo o container $Container"
$estado = docker inspect -f '{{.State.Status}}' $Container 2>$null
if ($LASTEXITCODE -ne 0) {
    throw "O container '$Container' não existe. Confira o nome com: docker ps -a"
}
if ($estado -ne 'running') {
    docker start $Container | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Falha no 'docker start $Container'." }
}
Ok "container em execução"

# ------------------------------------------------ 4. Esperar o banco abrir
# "running" só quer dizer que o processo subiu; o banco leva mais 1 a 3 min
# para abrir. Usamos o healthcheck da imagem e, se não houver, o log.
Passo "Aguardando o banco ficar pronto (1 a 3 min)"
$inicio = docker inspect -f '{{.State.StartedAt}}' $Container
$limite = (Get-Date).AddSeconds($TimeoutDb)
do {
    $saude = docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}sem-healthcheck{{end}}' $Container
    if ($saude -eq 'sem-healthcheck') {
        # --since evita achar a mensagem de uma inicialização anterior
        $pronto = docker logs --since $inicio $Container 2>&1 |
            Select-String 'DATABASE IS READY TO USE'
        if ($pronto) { $saude = 'healthy' }
    }
    if ($saude -ne 'healthy') {
        Write-Host -NoNewline '.'
        Start-Sleep -Seconds 5
    }
} until ($saude -eq 'healthy' -or (Get-Date) -gt $limite)
Write-Host ''
if ($saude -ne 'healthy') {
    throw "O banco não ficou pronto em $TimeoutDb s. Veja: docker logs $Container"
}
Ok "Oracle pronto (porta 1521, serviço FREEPDB1)"

# ------------------------------------------------------------ 5. venv
Passo "Ativando o ambiente virtual"
$ativar = Join-Path $Raiz '.venv\Scripts\Activate.ps1'
if (-not (Test-Path $ativar)) { throw "venv não encontrado em $ativar." }
. $ativar
# Python no Windows usa a página de código do console por padrão;
# com UTF-8 os acentos dos enunciados não quebram o print.
$env:PYTHONUTF8 = '1'
Ok "Python: $((Get-Command python).Source)"

# ------------------------------------------------------- 6. Claude Code
Passo "Conferindo o Claude Code"
if (Get-Command claude -ErrorAction SilentlyContinue) {
    Ok "claude $(claude --version)"
} else {
    Write-Warning "'claude' não está no PATH. O SDK depende do login feito por ele."
}

Write-Host "`nAmbiente pronto." -ForegroundColor Green
