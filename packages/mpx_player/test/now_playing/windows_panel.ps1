# What a media panel of Windows sees of the app whose tests run, and does to it:
# another process, through the system's own list of media sessions. Connects to a
# port of this device, reads one request a line there and answers each with one
# line of JSON.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
Add-Type -Namespace Panel -Name User -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)]
public static extern IntPtr FindWindowW(string type, string title);
[DllImport("user32.dll")]
public static extern bool SetForegroundWindow(IntPtr window);
[DllImport("user32.dll")]
public static extern bool IsWindowVisible(IntPtr window);
'@

$app = $args[1]
$socket = [System.Net.Sockets.TcpClient]::new('127.0.0.1', [int] $args[0])
$reader = [System.IO.StreamReader]::new($socket.GetStream())
$writer = [System.IO.StreamWriter]::new($socket.GetStream())
$writer.AutoFlush = $true
$null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStreamWithContentType, Windows.Storage.Streams, ContentType = WindowsRuntime]
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
  $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1
# A WinRT object goes through reflection: a plain call does not know its types.
$null = [Windows.Storage.Streams.IInputStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$asStream = [System.IO.WindowsRuntimeStreamExtensions].GetMethod('AsStreamForRead', [type[]] @([Windows.Storage.Streams.IInputStream]))

function Await($operation, [type] $type) {
  $task = $asTask.MakeGenericMethod($type).Invoke($null, @($operation))
  if (-not $task.Wait(5000)) { throw 'the system does not answer' }
  $task.Result
}

$manager = Await ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])

function Session {
  $manager.GetSessions() | Where-Object { $_.SourceAppUserModelId -like "*$app*" } | Select-Object -First 1
}

function Read-Session {
  $session = Session
  if ($null -eq $session) { return $null }
  $info = $session.GetPlaybackInfo()
  $timeline = $session.GetTimelineProperties()
  $texts = Await ($session.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
  $cover = $null
  if ($null -ne $texts.Thumbnail) {
    $stream = Await ($texts.Thumbnail.OpenReadAsync()) ([Windows.Storage.Streams.IRandomAccessStreamWithContentType])
    $bytes = [System.IO.MemoryStream]::new()
    $asStream.Invoke($null, [object[]] @($stream)).CopyTo($bytes)
    $cover = [Convert]::ToBase64String($bytes.ToArray())
  }
  $controls = @{}
  foreach ($property in $info.Controls.PSObject.Properties) {
    if ($property.Name -like 'Is*Enabled') { $controls[$property.Name] = $property.Value }
  }
  @{
    app = $session.SourceAppUserModelId
    title = $texts.Title
    artist = $texts.Artist
    album = $texts.AlbumTitle
    cover = $cover
    status = "$($info.PlaybackStatus)"
    rate = $info.PlaybackRate
    shuffled = $info.IsShuffleActive
    repeat = "$($info.AutoRepeatMode)"
    position = $timeline.Position.Ticks
    end = $timeline.EndTime.Ticks
    controls = $controls
  }
}

function Press($name, $value) {
  if ($name -eq 'open') {
    $window = [Panel.User]::FindWindowW('dev.mpx.now_playing', [NullString]::Value)
    if ($window -eq [IntPtr]::Zero) { return $false }
    if ([Panel.User]::IsWindowVisible($window)) { throw 'the window is seen' }
    return [Panel.User]::SetForegroundWindow($window)
  }
  $session = Session
  if ($null -eq $session) { return $false }
  $operation = switch ($name) {
    'play' { $session.TryPlayAsync() }
    'pause' { $session.TryPauseAsync() }
    'stop' { $session.TryStopAsync() }
    'previous' { $session.TrySkipPreviousAsync() }
    'next' { $session.TrySkipNextAsync() }
    'seek' { $session.TryChangePlaybackPositionAsync([long] $value) }
    'repeat' { $session.TryChangeAutoRepeatModeAsync([Windows.Media.MediaPlaybackAutoRepeatMode, Windows.Media, ContentType = WindowsRuntime]::$value) }
    'shuffle' { $session.TryChangeShuffleActiveAsync([bool]::Parse($value)) }
    'speed' { $session.TryChangePlaybackRateAsync([double] $value) }
  }
  Await $operation ([bool])
}

# The kinds of power requests the app holds.
function Wakes {
  $kind = ''
  $held = @()
  foreach ($line in (powercfg /requests)) {
    if ($line -match '^([A-Z]+):$') { $kind = $Matches[1] }
    elseif ($line -like "*$app*") { $held += $kind }
  }
  , $held
}

$writer.WriteLine('{"answer":"ready"}')
while ($null -ne ($line = $reader.ReadLine())) {
  $name, $what, $value = $line -split ' ', 3
  try {
    $answer = switch ($name) {
      'read' { Read-Session }
      'press' { Press $what $value }
      'wakes' { Wakes }
      'sessions' { , @($manager.GetSessions() | ForEach-Object { $_.SourceAppUserModelId }) }
    }
    $writer.WriteLine((ConvertTo-Json @{ answer = $answer } -Compress -Depth 4))
  } catch {
    $writer.WriteLine((ConvertTo-Json @{ error = "$_ $($_.ScriptStackTrace)" } -Compress))
  }
}
