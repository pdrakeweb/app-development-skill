# Finds PowerShell scripts that don't parse, and ones that overwrite their own parameters by accident. Names aren't
# case-sensitive: in a script with [switch]$Full, "$full = Get-Files" is an assignment to that switch, and fails there. The
# parser says nothing, and neither does a run that doesn't reach the line.
#   check-scripts [-Path <files or folders>]     the project's own scripts when none are given
# Exit codes: 0 nothing found, 1 something found, 64 nothing to read.
#
# A finding is an assignment, or a foreach variable, in the same scope as the parameter, that
#   - spells it with other capitals (the same capitals are taken as meant: $Paths = @($Paths -split ','))
#   - or gives a [switch] anything but $true, $false, a comparison or -not
#   - or is at the top of a script this one dot-sources: it lands in this one's parameters
param([string[]]$Path)
$ErrorActionPreference = 'Stop'
# With -File, "a,b" arrives as one string even for [string[]].
$Path = @($Path | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$scripts = @(if ($Path.Count) {
    foreach ($p in $Path) { if (Test-Path $p -PathType Container) { Get-ChildItem $p -Recurse -File -Filter *.ps1 } elseif (Test-Path $p) { Get-Item $p } else { Write-Host "No such file or folder: $p"; exit 64 } }
} else { git ls-files '*.ps1' | Where-Object { Test-Path $_ } | Get-Item }) | Sort-Object FullName -Unique
$scripts = @($scripts)
if (-not $scripts.Count) { Write-Host 'No PowerShell scripts here.'; exit 64 }

function Read-Script([string]$file) { $errors = $null; $ast = [Management.Automation.Language.Parser]::ParseFile($file, [ref]$null, [ref]$errors); @{ Ast = $ast; Errors = @($errors) } }
# Everything of one type in a scope. A function, or a block with parameters of its own, is another scope.
function Get-InScope($Scope, [string]$Type) {
    $Scope.FindAll({ param($n) $n.GetType().Name -eq $Type }, $true) | Where-Object {
        $mine = $true
        for ($up = $_.Parent; $up -and $up -ne $Scope; $up = $up.Parent) {
            if ($up -is [Management.Automation.Language.FunctionDefinitionAst] -or ($up -is [Management.Automation.Language.ScriptBlockAst] -and $up.ParamBlock)) { $mine = $false; break }
        }
        $mine
    }
}
# The variables a scope sets: Name, Line, and Value (the right side, when only one is set).
function Get-Set($Scope) {
    foreach ($a in Get-InScope $Scope 'AssignmentStatementAst') {
        $left = $a.Left; while ($left -is [Management.Automation.Language.AttributedExpressionAst]) { $left = $left.Child }
        $many = $left -is [Management.Automation.Language.ArrayLiteralAst]
        foreach ($v in $(if ($many) { $left.Elements } else { $left })) {
            if ($v -is [Management.Automation.Language.VariableExpressionAst] -and $v.VariablePath.IsUnqualified) {
                [pscustomobject]@{ Name = $v.VariablePath.UserPath; Line = $v.Extent.StartLineNumber; Value = $(if (-not $many) { $a.Right.Extent.Text }); From = '' }
            }
        }
    }
    foreach ($f in Get-InScope $Scope 'ForEachStatementAst') { [pscustomobject]@{ Name = $f.Variable.VariablePath.UserPath; Line = $f.Variable.Extent.StartLineNumber; Value = $null; From = '' } }
}
# The scripts a script dot-sources at its top, and theirs, by the file name in the line. One named at run time can't be followed.
function Get-Sourced($Ast, [string]$Folder, [hashtable]$Seen) {
    foreach ($c in Get-InScope $Ast 'CommandAst' | Where-Object { $_.InvocationOperator -eq 'Dot' }) {
        foreach ($s in $c.FindAll({ param($n) $n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value -match '\.ps1$' }, $true)) {
            $file = [IO.Path]::GetFullPath((Join-Path $Folder ($s.Value -replace '\\', '/')))
            if ($Seen[$file] -or -not (Test-Path $file)) { continue }
            $Seen[$file] = $true; $its = (Read-Script $file).Ast
            [pscustomobject]@{ File = $file; Ast = $its }; Get-Sourced $its (Split-Path $file) $Seen
        }
    }
}
$fine = '^\$(true|false)$|^(-not\b|!)|\s-[ci]?(not)?(eq|ne|gt|ge|lt|le|like|match|contains|in|and|or|is)\s|^\[(bool|switch)\]'

$found = 0
foreach ($file in $scripts) {
    $name = [IO.Path]::GetRelativePath((Get-Location).Path, $file.FullName) -replace '\\', '/'
    $script = Read-Script $file.FullName
    foreach ($e in $script.Errors | Where-Object { $_ }) { $found++; Write-Host "${name}:$($e.Extent.StartLineNumber): $($e.Message)" }
    if (@($script.Errors | Where-Object { $_ }).Count) { continue }
    $scopes = @(@{ Body = $script.Ast; Params = @($script.Ast.ParamBlock.Parameters) }) +
        @($script.Ast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { @{ Body = $_.Body; Params = @($_.Parameters) + @($_.Body.ParamBlock.Parameters) } })
    foreach ($s in $scopes) {
        $params = @($s.Params | Where-Object { $_ }); if (-not $params.Count) { continue }
        $set = @(Get-Set $s.Body)
        if ($s.Body -eq $script.Ast) {
            foreach ($d in Get-Sourced $script.Ast $file.DirectoryName @{}) { foreach ($v in Get-Set $d.Ast) { $v.From = Split-Path $d.File -Leaf; $set += $v } }
        }
        foreach ($p in $params) {
            $its = $p.Name.VariablePath.UserPath; $isSwitch = $p.StaticType -eq [switch]
            foreach ($v in $set | Where-Object { $_.Name -eq $its }) {
                $why = if ($v.From) { "$($v.From):$($v.Line) sets `$$($v.Name), which lands in this script's parameter `$$its" }
                       elseif ($v.Name -cne $its) { "`$$($v.Name) is the parameter `$$its$(if ($isSwitch) { ', a switch' })" }
                       elseif ($isSwitch -and $v.Value -notmatch $fine) { "the switch `$$its is given something that isn't true or false" }
                if ($why) { $found++; Write-Host "${name}:$(if ($v.From) { $p.Extent.StartLineNumber } else { $v.Line }): $why" }
            }
        }
    }
}
if ($found) { Write-Host "$found found in $($scripts.Count) scripts. Give the variable another name."; exit 1 }
Write-Host "PASS: $($scripts.Count) scripts parse, and none overwrites a parameter"
exit 0
