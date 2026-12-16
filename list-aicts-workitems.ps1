$collection = "https://tfs.icts.kuleuven.be/tfs/ICTS"
$project = "AICTS"
$pat = "PLATSHOUDER"
$csvPath = Join-Path $PSScriptRoot "aicts-workitems.csv"

$base64Pat = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$pat"))
$headers = @{ Authorization = "Basic $base64Pat" }

$wiqlBody = @{
    query = "SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = '$project' AND [Custom.ReflectedWorkItemId] <> '' ORDER BY [System.Id]"
} | ConvertTo-Json

$wiqlResult = Invoke-RestMethod -Uri "$collection/$project/_apis/wit/wiql?api-version=4.1" -Method Post -Headers $headers -Body $wiqlBody -ContentType "application/json"

$ids = @($wiqlResult.workItems | Select-Object -ExpandProperty id)
$workItems = [System.Collections.Generic.List[object]]::new()
$pageSize = 200

for ($i = 0; $i -lt $ids.Count; $i += $pageSize) {
    $batch = $ids[$i..([Math]::Min($i + $pageSize - 1, $ids.Count - 1))]
    $idList = $batch -join ","
    $result = Invoke-RestMethod -Uri "$collection/_apis/wit/workitems?ids=$idList&fields=System.Id,System.WorkItemType,Custom.ReflectedWorkItemId&api-version=4.1" -Method Get -Headers $headers

    foreach ($item in $result.value) {
        $reflected = $item.fields.'Custom.ReflectedWorkItemId'
        $oldId = if ($reflected -match "(\d+)$") { $Matches[1] } else { "" }

        $workItems.Add([PSCustomObject]@{
            type    = $item.fields.'System.WorkItemType'
            newid   = $item.id
            oldid   = $oldId
            "old-url" = $reflected
            "new-url" = "$collection/$project/_workitems/edit/$($item.id)"
        })
    }

    Write-Progress -Activity "Work items ophalen" -Status "$($i + $batch.Count) / $($ids.Count)" -PercentComplete (($i + $batch.Count) / $ids.Count * 100)
}

Write-Progress -Activity "Work items ophalen" -Completed

$workItems | Format-Table -AutoSize
$workItems | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
