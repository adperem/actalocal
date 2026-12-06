<#
.SYNOPSIS
  Sintetiza cada turno de los guiones de bench/guiones con las voces es-ES de Windows (OneCore).
.DESCRIPTION
  No descarga nada: usa las voces instaladas (Helena, Laura, Pablo). Escribe un WAV por turno en
  bench/datos/sinteticos/<id>/turno-NNN.wav. Después, `python -I bench/montar_audio.py` los une a 16 kHz.
  Windows PowerShell 5.1.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File bench\sintetizar.ps1
#>
$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot

Add-Type -AssemblyName System.Runtime.WindowsRuntime
[void][Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime]
[void][Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType = WindowsRuntime]

$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
function Esperar($operacion, [Type]$tipo) {
  $tarea = $asTask.MakeGenericMethod($tipo).Invoke($null, @($operacion))
  [void]$tarea.Wait(-1)
  $tarea.Result
}

$sintetizador = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
$voces = @{}
foreach ($v in [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices) {
  if ($v.Language -eq 'es-ES') { $voces[$v.DisplayName.Split(' ')[1]] = $v }
}
if ($voces.Count -eq 0) { throw 'No hay voces es-ES de OneCore instaladas.' }
Write-Host ("Voces es-ES: " + (($voces.Keys | Sort-Object) -join ', '))

$utf8 = New-Object System.Text.UTF8Encoding($false)
foreach ($archivo in Get-ChildItem (Join-Path $raiz 'bench\guiones') -Filter *.json) {
  $guion = [System.IO.File]::ReadAllText($archivo.FullName, $utf8) | ConvertFrom-Json
  $destino = Join-Path $raiz "bench\datos\sinteticos\$($guion.id)"
  New-Item -ItemType Directory -Force -Path $destino | Out-Null
  $n = 0
  foreach ($turno in $guion.turnos) {
    $hablante = $turno[0]; $texto = $turno[1]
    $nombreVoz = $guion.voces.$hablante
    if (-not $voces.ContainsKey($nombreVoz)) { throw "Voz $nombreVoz no instalada (guion $($guion.id))" }
    $sintetizador.Voice = $voces[$nombreVoz]
    $flujo = Esperar ($sintetizador.SynthesizeTextToStreamAsync($texto)) ([Windows.Media.SpeechSynthesis.SpeechSynthesisStream])
    $lector = New-Object Windows.Storage.Streams.DataReader($flujo.GetInputStreamAt(0))
    $tam = [uint32]$flujo.Size
    [void](Esperar ($lector.LoadAsync($tam)) ([uint32]))
    $bytes = New-Object byte[] $tam
    $lector.ReadBytes($bytes)
    $lector.Dispose(); $flujo.Dispose()
    [System.IO.File]::WriteAllBytes((Join-Path $destino ('turno-{0:D3}.wav' -f $n)), $bytes)
    $n++
  }
  Write-Host "$($guion.id): $n turnos"
}
