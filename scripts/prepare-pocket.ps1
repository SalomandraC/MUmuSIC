$ErrorActionPreference = 'Stop'
$app = Join-Path $PSScriptRoot '../tier-maker/tiermaker/android/app'
$revision = '9ab072ebbe8ae679f6a35090979fe58c8659dc11'
$source = Join-Path $app ".pocket/llama.cpp-$revision"
$archive = Join-Path (Split-Path $source) 'source.zip'
New-Item -ItemType Directory -Force (Split-Path $archive) | Out-Null
$sha = 'F87556FCDDFA2089F511A9CD7D33F54831F416C87369732AA3A1EB129A35503E'
if (!(Test-Path $archive) -or (Get-FileHash $archive).Hash -ne $sha) {
    Invoke-WebRequest "https://codeload.github.com/ggml-org/llama.cpp/zip/$revision" -OutFile $archive -UseBasicParsing
}
if ((Get-FileHash $archive).Hash -ne $sha) { throw 'Неверная контрольная сумма llama.cpp' }
$marker = Join-Path $source '.pocket-revision'
if (!(Test-Path $marker) -or (Get-Content $marker -Raw).Trim() -ne $revision) {
    tar -xf $archive -C (Split-Path $source)
    if ($LASTEXITCODE) { throw 'Не удалось распаковать llama.cpp' }
    Set-Content $marker $revision
}
Copy-Item "$source/LICENSE" "$app/src/main/assets/pocket/LICENSE-llama.txt" -Force
$weights = Join-Path $app 'src/main/assets/pocket/model.gguf'
$expected = 'A281C127E388B16537FD3F5D31AB32D3F87739E6DC514AC1093C80D9EAC8D097'
if ((Test-Path $weights) -and (Get-FileHash $weights).Hash -eq $expected) { return }
$url = 'https://huggingface.co/taobao-mnn/MNN-Pocket-0.3B-GGUF/resolve/791b7e92fa790a5ca5bbd7604feb1ce1d2429d14/MNN-Pocket-0.3B-Instruct-Q4_1.gguf?download=true'
$temp = [System.IO.Path]::GetTempFileName()
try {
    Invoke-WebRequest -Uri $url -OutFile $temp -UseBasicParsing
    if ((Get-FileHash $temp).Hash -ne $expected) { throw 'Контрольная сумма весов не совпадает' }
    Move-Item $temp $weights -Force
} finally {
    if (Test-Path $temp) { Remove-Item -LiteralPath $temp }
}
