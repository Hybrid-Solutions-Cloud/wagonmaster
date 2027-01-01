#Requires -Version 7.0

# Which alerts are due, and the post to the Teams channel. The record of what was sent is kept
# in status.json, so a restart of the monitor does not repeat everything.

function Update-HCSAlertRecord {
    # Merges this run's alerts with the record of earlier runs. Returns the new record and the
    # keys that are due. KeepMissing holds on to entries when a reading failed.
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Changes an object in memory only.')]
    param(
        [object[]]$Alert = @(),
        $Record,
        $LastDigest,
        [bool]$KeepMissing,
        [Parameter(Mandatory)][datetime]$Now
    )
    $digestSentAt = ConvertTo-HCSUtc $LastDigest
    $digestDue = -not $digestSentAt -or ($Now - $digestSentAt).TotalHours -ge 24
    $new = [ordered]@{}
    $due = [System.Collections.Generic.List[string]]::new()
    foreach ($item in $Alert) {
        if ($new.Contains($item.Key)) { continue }
        $old = Get-HCSAlertEntry -Record $Record -Key $item.Key
        $lastSent = ConvertTo-HCSUtc (Get-HCSValue $old 'lastSent')
        $pending = ConvertTo-HCSUtc (Get-HCSValue $old 'pendingSince')
        $age = if ($lastSent) { ($Now - $lastSent).TotalHours } else { $null }
        # Kept only while the window stays open, so a window that opens alerts again at once,
        # even when the daily message has already carried this one.
        $sentInWindow = $item.Window -and [bool](Get-HCSValue $old 'sentInWindow')
        $isDue = [bool]$pending
        if (-not $isDue) {
            $isDue = switch ($item.Repeat) {
                'digest' { if ($item.Window) { -not $sentInWindow } else { $digestDue } }
                'once' { $null -eq $age }
                'hourly' { $null -eq $age -or $age -ge 1 }
                'daily' { $null -eq $age -or $age -ge 24 }
                'windowDaily' { $null -eq $age -or $age -ge $(if ($item.Window) { 1 } else { 24 }) }
                'windowHourly' { $null -eq $age -or ($item.Window -and $age -ge 1) }
            }
        }
        $new[$item.Key] = [ordered]@{
            text         = $item.Text
            digest       = $item.Repeat -eq 'digest' -and -not $item.Window
            window       = [bool]$item.Window
            sentInWindow = $sentInWindow
            lastSent     = ConvertTo-HCSTimeText $lastSent
            pendingSince = ConvertTo-HCSTimeText $pending
        }
        if ($isDue) { $due.Add($item.Key) }
    }
    # An alert that was never delivered stays until it is, even if its cause has gone.
    $oldKeys = if ($Record -is [System.Collections.IDictionary]) { @($Record.Keys) } elseif ($Record) { @($Record.PSObject.Properties | ForEach-Object Name) } else { @() }
    foreach ($key in $oldKeys) {
        if ($new.Contains($key)) { continue }
        $old = Get-HCSAlertEntry -Record $Record -Key $key
        $pending = ConvertTo-HCSUtc (Get-HCSValue $old 'pendingSince')
        if ($pending -or $KeepMissing) {
            $new[$key] = [ordered]@{
                text         = [string](Get-HCSValue $old 'text')
                digest       = [bool](Get-HCSValue $old 'digest')
                window       = [bool](Get-HCSValue $old 'window')
                sentInWindow = [bool](Get-HCSValue $old 'sentInWindow')
                lastSent     = ConvertTo-HCSTimeText (Get-HCSValue $old 'lastSent')
                pendingSince = ConvertTo-HCSTimeText $pending
            }
            if ($pending) { $due.Add($key) }
        }
    }
    [pscustomobject]@{ Record = $new; Due = $due.ToArray() }
}

function Get-HCSAlertEntry {
    # Keys hold dots and bars, so they are not read as a path.
    param($Record, [Parameter(Mandatory)][string]$Key)
    if ($null -eq $Record) { return $null }
    if ($Record -is [System.Collections.IDictionary]) { return $Record[$Key] }
    $property = $Record.PSObject.Properties[$Key]
    if ($property) { return $property.Value }
    return $null
}

function Send-HCSTeamsMessage {
    # One Adaptive Card to a Workflows webhook. Returns $true when it was accepted. The address
    # is a secret, so neither it nor an error message that could hold it is ever written out.
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$VaultName, [Parameter(Mandatory)][string]$SecretName, [Parameter(Mandatory)][string[]]$Line)
    try {
        $address = [string](Get-AzKeyVaultSecret -VaultName $VaultName -Name $SecretName -AsPlainText)
        if ($address -notmatch '^https://') { return $false }
        $blocks = @([ordered]@{ type = 'TextBlock'; text = 'Wagonmaster Trailboss Monitor'; weight = 'bolder'; wrap = $true })
        $blocks += @($Line | ForEach-Object { [ordered]@{ type = 'TextBlock'; text = $_; wrap = $true } })
        $message = [ordered]@{
            type        = 'message'
            attachments = @([ordered]@{
                    contentType = 'application/vnd.microsoft.card.adaptive'
                    content     = [ordered]@{ '$schema' = 'http://adaptivecards.io/schemas/adaptive-card.json'; type = 'AdaptiveCard'; version = '1.2'; body = $blocks }
                })
        }
        $body = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $message -Depth 10 -Compress))
        $response = Invoke-HCSWeb -Method POST -Uri $address -Body $body -ContentType 'application/json'
        # Teams can answer 200 and still say in the text that it throttled the message.
        $text = [System.Text.Encoding]::UTF8.GetString([byte[]]$response.Bytes)
        return ($response.StatusCode -in 200, 202) -and ($text -notmatch 'HTTP error 429')
    }
    catch {
        Write-Warning 'The alert could not be posted to Teams.'
        return $false
    }
}

function Send-HCSDueAlert {
    # Posts the due alerts, 25 to a message and at most three messages a run (Teams limits the
    # size and the rate), and updates the record. What was not sent waits for the next run.
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Update, [Parameter(Mandatory)]$Config, [Parameter(Mandatory)][datetime]$Now)
    $due = @($Update.Due)
    $sent = 0
    $digestSent = $false
    for ($start = 0; $start -lt $due.Count; $start += 25) {
        $keys = @($due[$start..([math]::Min($start + 24, $due.Count - 1))])
        $delivered = $false
        if ($start -lt 75) {
            $lines = @($keys | ForEach-Object { [string]$Update.Record[$_].text })
            $delivered = Send-HCSTeamsMessage -VaultName ([string](Get-HCSValue $Config 'key_vault_name')) -SecretName ([string](Get-HCSValue $Config 'alert_secret_name')) -Line $lines
        }
        foreach ($key in $keys) {
            $entry = $Update.Record[$key]
            if ($delivered) {
                $entry.lastSent = ConvertTo-HCSTimeText $Now
                $entry.pendingSince = $null
                $entry.sentInWindow = $entry.window
                if ($entry.digest) { $digestSent = $true }
                $sent++
            }
            elseif (-not $entry.pendingSince) { $entry.pendingSince = ConvertTo-HCSTimeText $Now }
        }
    }
    [pscustomobject]@{ Sent = $sent; DigestSent = $digestSent }
}
