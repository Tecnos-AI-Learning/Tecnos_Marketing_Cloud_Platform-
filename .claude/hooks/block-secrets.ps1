# PreToolUse hook: blocks Claude from touching secret files (.env, keys, credentials).
# Reads the tool call as JSON on stdin. Exit 0 = allow, exit 2 = block (stderr is shown to Claude).
# Fails closed: if the input cannot be parsed, the call is blocked.

$ErrorActionPreference = 'Stop'

function Block([string]$reason) {
    [Console]::Error.WriteLine("Access to secret files is blocked by project policy ($reason). " +
        "Credentials live in .env and must never be read, printed or edited by Claude. " +
        "Use .env.example for variable names.")
    exit 2
}

try {
    $raw = [Console]::In.ReadToEnd()
    $call = $raw | ConvertFrom-Json
} catch {
    Block 'hook could not parse tool input'
}

$tool = [string]$call.tool_name
$inp = $call.tool_input
if ($null -eq $inp) { exit 0 }

# Which fields to inspect, per tool. Grep's search pattern is not checked, so searching code for
# "process.env" still works; its path and glob are checked.
$fields = switch -Regex ($tool) {
    '^(Bash|PowerShell)$'                  { @('command') }
    '^Grep$'                               { @('path', 'glob') }
    '^Glob$'                               { @('path', 'pattern') }
    '^(Read|Edit|Write|MultiEdit)$'        { @('file_path') }
    '^NotebookEdit$'                       { @('notebook_path') }
    default                                { @('file_path', 'path', 'command') }
}

# A token boundary before the name: start, whitespace, path separator, quote, '=', ':', '*', '(' or ','.
$b = '(^|[\s/\\''"=:*(,])'
$rules = @(
    @{ name = '.env file';           re = "$b\.env(?!\.example\b)[.\w-]*(?=$|[\s'"";|&)<>,*])" },
    @{ name = 'key/certificate';     re = "$b[^\s'""`$;|&()<>,]*\.(pem|key|p12|pfx|jks|keystore)(?=$|[\s'"";|&)<>,])" },
    @{ name = 'SSH private key';     re = "$b(id_rsa|id_ed25519)(?!\.pub)" },
    @{ name = 'secrets directory';   re = "$b\.?secrets[/\\]" },
    @{ name = 'credentials file';    re = "$b(credentials|service-account)[^/\\\s]*\.json" }
)

foreach ($f in $fields) {
    $value = $inp.$f
    if ([string]::IsNullOrEmpty($value)) { continue }
    foreach ($r in $rules) {
        if ([regex]::IsMatch([string]$value, $r.re, 'IgnoreCase')) { Block $r.name }
    }
}

exit 0
