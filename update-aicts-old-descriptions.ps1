$sourceCollection = "https://tfs.icts.kuleuven.be/tfs/DefaultCollection"
$targetCollection = "https://tfs.icts.kuleuven.be/tfs/ICTS"
$project = "AICTS"
$patSource = "PLATSHOUDER"
$patTarget = "PLATSHOUDER"
$prefix = "Dit kaartje is gemigreerd naar de nieuwe omgeving: "
$filterIds = @(47894, 49070, 40834)
$failedPath = Join-Path $PSScriptRoot "mislukte-items.csv"

$base64PatSource = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$patSource"))
$base64PatTarget = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$patTarget"))
$headersSource = @{ Authorization = "Basic $base64PatSource" }
$headersTarget = @{ Authorization = "Basic $base64PatTarget" }

$wiqlBody = @{
    query = "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = '$project' AND [Custom.ReflectedWorkItemId] <> '' ORDER BY [System.Id]"
} | ConvertTo-Json

$wiqlResult = Invoke-RestMethod -Uri "$targetCollection/$project/_apis/wit/wiql?api-version=4.1" -Method Post -Headers $headersTarget -Body $wiqlBody -ContentType "application/json"

$ids = @($wiqlResult.workItems | Select-Object -ExpandProperty id)
if ($filterIds.Count -gt 0) { $ids = @($ids | Where-Object { $filterIds -contains $_ }) }

$migrated = [System.Collections.Generic.List[object]]::new()
$failed = [System.Collections.Generic.List[object]]::new()
$pageSize = 200

for ($i = 0; $i -lt $ids.Count; $i += $pageSize) {
    $batch = $ids[$i..([Math]::Min($i + $pageSize - 1, $ids.Count - 1))]
    $idList = $batch -join ","
    $result = Invoke-RestMethod -Uri "$targetCollection/_apis/wit/workitems?ids=$idList&fields=System.Id,Custom.ReflectedWorkItemId&api-version=4.1" -Method Get -Headers $headersTarget

    foreach ($item in $result.value) {
        $migrated.Add([PSCustomObject]@{
            newid = $item.id
            url   = $item.fields.'Custom.ReflectedWorkItemId'
        })
    }

    Write-Progress -Activity "Gemigreerde items ophalen" -Status "$($i + $batch.Count) / $($ids.Count)" -PercentComplete (($i + $batch.Count) / $ids.Count * 100)
}

Write-Progress -Activity "Gemigreerde items ophalen" -Completed

for ($j = 0; $j -lt $migrated.Count; $j++) {
    if ($migrated[$j].url -match "(\d+)$") {
        $newUrl = "$targetCollection/$project/_workitems/edit/$($migrated[$j].newid)"
        $body = ConvertTo-Json -InputObject @(@{ op = "add"; path = "/fields/System.Description"; value = "$prefix<a href=\"$newUrl\">$newUrl</a>" })

        try {
            Invoke-RestMethod -Uri "$sourceCollection/$project/_apis/wit/workitems/$($Matches[1])?api-version=4.1" -Method Patch -Headers $headersSource -ContentType "application/json-patch+json" -Body $body | Out-Null
        } catch {
            $failed.Add([PSCustomObject]@{
                newid = $migrated[$j].newid
                oldid = $Matches[1]
                url   = $migrated[$j].url
                error = $_.Exception.Message
            })
        }
    }

    Write-Progress -Activity "Beschrijvingen bijwerken" -Status "$($j + 1) / $($migrated.Count)" -PercentComplete (($j + 1) / $migrated.Count * 100)
}

Write-Progress -Activity "Beschrijvingen bijwerken" -Completed

if ($failed.Count -gt 0) {
    $failed | Export-Csv -Path $failedPath -NoTypeInformation -Encoding UTF8
}
