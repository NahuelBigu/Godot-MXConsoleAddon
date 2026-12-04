param([Parameter(Mandatory=$true)][string]$Godot)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$stage = Join-Path ([IO.Path]::GetTempPath()) ('GodotMxRegression-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force "$stage/addons","$stage/tests" | Out-Null
Copy-Item -LiteralPath "$repo/addons/mx_creative_console" -Destination "$stage/addons" -Recurse
Copy-Item -LiteralPath "$PSScriptRoot/editor_runner" -Destination "$stage/addons" -Recurse
Copy-Item -LiteralPath "$PSScriptRoot/bridge_regression.gd" -Destination "$stage/tests"
@"
config_version=5
[application]
config/name="MX regression fixture"
[rendering]
renderer/rendering_method="gl_compatibility"
[editor_plugins]
enabled=PackedStringArray("res://addons/mx_creative_console/plugin.cfg","res://addons/editor_runner/plugin.cfg")
"@ | Set-Content "$stage/project.godot"
& $Godot --headless --editor --path $stage --import --quit
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& $Godot --headless --editor --path $stage -- --mx-regression
exit $LASTEXITCODE

