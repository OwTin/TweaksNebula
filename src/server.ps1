param(
    [int]$Port = 0,
    [switch]$NoBrowser
)

$ErrorActionPreference = 'SilentlyContinue'

# If an earlier background saturation worker exists, signal it to release MagInitialize and exit
try {
    $oldEv = [System.Threading.EventWaitHandle]::OpenExisting('Local\XowTinSatStop')
    $oldEv.Set() | Out-Null
    $oldEv.Dispose()
    Start-Sleep -Milliseconds 150
} catch {}

$script:magInited = $false
$script:satPercent = 100
$script:satKeep = $true

function Ensure-WinMag {
    if (-not ('WinMag' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class WinMag {
    [DllImport("Magnification.dll")] public static extern bool MagInitialize();
    [DllImport("Magnification.dll")] public static extern bool MagUninitialize();
    [DllImport("Magnification.dll")] public static extern bool MagSetFullscreenColorEffect(float[] pEffect);
}
"@
    }
    if (-not $script:magInited) {
        $script:magInited = [WinMag]::MagInitialize()
    }
    return $script:magInited
}

function Set-MonitorSaturation([int]$percent) {
    $p = [Math]::Max(0, [Math]::Min(200, $percent))
    if (-not (Ensure-WinMag)) { return $false }
    $s = [float]($p / 100.0)
    $rw = [float]0.3086
    $gw = [float]0.6094
    $bw = [float]0.0820
    $sr = [float]((1.0 - $s) * $rw)
    $sg = [float]((1.0 - $s) * $gw)
    $sb = [float]((1.0 - $s) * $bw)
    $mat = [float[]]@(
        ($sr + $s), $sr, $sr, 0, 0,
        $sg, ($sg + $s), $sg, 0, 0,
        $sb, $sb, ($sb + $s), 0, 0,
        0, 0, 0, 1, 0,
        0, 0, 0, 0, 1
    )
    $ok = [WinMag]::MagSetFullscreenColorEffect($mat)
    if ($ok) { $script:satPercent = $p }
    return $ok
}

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

# Pick a free TCP port if not provided
if ($Port -le 0) {
    $tcp = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $tcp.Start()
    $Port = ($tcp.LocalEndpoint).Port
    $tcp.Stop()
}

$htmlPath = Join-Path $PSScriptRoot 'index.html'
$url = "http://127.0.0.1:$Port/"

function Get-LiveStates {
    $s = @{}

    $scheme = (powercfg /getactivescheme 2>$null | Out-String)
    $s['power_plan'] = ($scheme -match 'e9a42b02-d5df-448d-aa00-03f14749eb62|e9a42b02-d5df-448d-aa00-03f14749eb61|8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c')

    $hags = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name HwSchMode -ErrorAction SilentlyContinue).HwSchMode
    $gm = (Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -Name AutoGameModeEnabled -ErrorAction SilentlyContinue).AutoGameModeEnabled
    $s['hags_gamemode'] = ($hags -eq 2 -and $gm -ne 0)

    $dvr1 = (Get-ItemProperty 'HKCU:\System\GameConfigStore' -Name GameDVR_Enabled -ErrorAction SilentlyContinue).GameDVR_Enabled
    $dvr2 = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' -Name AppCaptureEnabled -ErrorAction SilentlyContinue).AppCaptureEnabled
    $s['no_gamedvr'] = ($dvr1 -eq 0 -and $dvr2 -eq 0)

    $w32 = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name Win32PrioritySeparation -ErrorAction SilentlyContinue).Win32PrioritySeparation
    $pt = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name PowerThrottlingOff -ErrorAction SilentlyContinue).PowerThrottlingOff
    $s['mmcss_priority'] = ($w32 -eq 38 -and $pt -eq 1)

    $bg = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name GlobalUserDisabled -ErrorAction SilentlyContinue).GlobalUserDisabled
    $tr = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name EnableTransparency -ErrorAction SilentlyContinue).EnableTransparency
    $s['no_bg_telemetry'] = ($bg -eq 1 -and $tr -eq 0)

    $ms = (Get-ItemProperty 'HKCU:\Control Panel\Mouse' -Name MouseSpeed -ErrorAction SilentlyContinue).MouseSpeed
    $sk = (Get-ItemProperty 'HKCU:\Control Panel\Accessibility\StickyKeys' -Name Flags -ErrorAction SilentlyContinue).Flags
    $s['mouse_keys'] = ($ms -eq '0' -and $sk -eq '506')

    $do = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name DODownloadMode -ErrorAction SilentlyContinue).DODownloadMode
    $s['net_gaming'] = ($do -eq 0)

    $ifeo = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\ROB RUN.exe\PerfOptions' -Name CpuPriorityClass -ErrorAction SilentlyContinue).CpuPriorityClass
    $s['robrun_ifeo'] = ($ifeo -eq 3)

    $gpuKey = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $gpuProps = $null
    if (Test-Path $gpuKey) { $gpuProps = (Get-ItemProperty $gpuKey).PSObject.Properties }

    $fsoKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
    $fsoProps = $null
    if (Test-Path $fsoKey) { $fsoProps = (Get-ItemProperty $fsoKey).PSObject.Properties }

    $vfx = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' -Name VisualFXSetting -ErrorAction SilentlyContinue).VisualFXSetting
    $s['extreme_tweaks'] = ($vfx -eq 2)

    foreach ($gExe in @('ROB RUN.exe','PioneerGame.exe','Discovery.exe','cs2.exe','FortniteClient-Win64-Shipping.exe','RobloxPlayerBeta.exe')) {
        $gVal = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$gExe\PerfOptions" -Name CpuPriorityClass -ErrorAction SilentlyContinue).CpuPriorityClass
        $s["game_$gExe"] = ($gVal -eq 3)
        $hasGpu = $false
        if ($gpuProps) {
            foreach ($p in $gpuProps) {
                if ($p.Name -like "*$gExe*" -and $p.Value -eq 'GpuPreference=2;') { $hasGpu = $true; break }
            }
        }
        $s["gpu_$gExe"] = $hasGpu
        $hasFso = $false
        if ($fsoProps) {
            foreach ($p in $fsoProps) {
                if ($p.Name -like "*$gExe*" -and ([string]$p.Value) -like '*DISABLEDXMAXIMIZEDWINDOWEDMODE*') { $hasFso = $true; break }
            }
        }
        $s["fso_$gExe"] = $hasFso
    }

    $s['robrun_gpu'] = $s['gpu_ROB RUN.exe']

    $robPotato = $false
    $robSettingsDir = "$env:USERPROFILE\AppData\LocalLow\Kefir\ROB RUN\settings"
    if (Test-Path $robSettingsDir) {
        $dat = Get-ChildItem -Path $robSettingsDir -Filter 'settings_steam_4262460_*.dat' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($dat) {
            try {
                $obj = Get-Content $dat.FullName -Raw | ConvertFrom-Json
                if ($obj.global_texture_mipmap_limit -ge 3) {
                    $robPotato = $true
                }
            } catch {}
        }
    }
    $s['robrun_potato'] = $robPotato

    return $s
}

function Find-GameExe([string]$exeName) {
    if ($exeName -eq 'RobloxPlayerBeta.exe') {
        $rRoots = @(
            "$env:LOCALAPPDATA\Roblox\Versions",
            "$env:LOCALAPPDATA\Bloxstrap\Versions",
            "$env:LOCALAPPDATA\Fishstrap\Versions",
            "${env:ProgramFiles(x86)}\Roblox\Versions"
        )
        foreach ($rr in $rRoots) {
            if (Test-Path $rr) {
                $hit = Get-ChildItem -Path $rr -Filter 'RobloxPlayerBeta.exe' -Recurse -Depth 2 -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                if ($hit) { return $hit.FullName }
            }
        }
    }
    $sp = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if (-not $sp) { $sp = 'C:\Program Files (x86)\Steam' }
    $sp = $sp -replace '/', '\'
    $libs = @($sp)
    $vdf = Join-Path $sp 'steamapps\libraryfolders.vdf'
    if (Test-Path $vdf) {
        $c = Get-Content $vdf -Raw
        [regex]::Matches($c, '"path"\s+"([^"]+)"') | ForEach-Object { $libs += ($_.Groups[1].Value -replace '\\\\', '\' -replace '/', '\') }
    }
    foreach ($l in ($libs | Select-Object -Unique)) {
        $common = Join-Path $l 'steamapps\common'
        if (Test-Path $common) {
            $hit = Get-ChildItem -Path $common -Filter $exeName -Recurse -Depth 4 -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($hit) { return $hit.FullName }
        }
    }
    if ($exeName -eq 'FortniteClient-Win64-Shipping.exe') {
        foreach ($ep in @('C:\Program Files\Epic Games\Fortnite\FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe', 'D:\Epic Games\Fortnite\FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe')) {
            if (Test-Path $ep) { return $ep }
        }
    }
    return $null
}

function Set-RegDword($Path, $Name, $Value) {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    Set-ItemProperty -Path $Path -Name $Name -Value ([int]$Value) -Type DWord -Force
}

function Set-RegString($Path, $Name, $Value) {
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    Set-ItemProperty -Path $Path -Name $Name -Value ([string]$Value) -Type String -Force
}

function Apply-Toggle($id, [bool]$enable) {
    switch ($id) {
        'power_plan' {
            if ($enable) {
                $guid = 'e9a42b02-d5df-448d-aa00-03f14749eb62'
                powercfg /setactive $guid *>$null
                if ($LASTEXITCODE -ne 0) {
                    powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $guid *>$null
                    powercfg /setactive $guid *>$null
                }
                if ($LASTEXITCODE -ne 0) {
                    powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c *>$null
                }
                powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR CPMINCORES 100 *>$null
                powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 *>$null
                powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0 *>$null
                powercfg /setactive SCHEME_CURRENT *>$null
                Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0
                return 'Plan Máximo Rendimiento y núcleos activos aplicados.'
            } else {
                powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e *>$null
                powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR CPMINCORES 5 *>$null
                powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 1 *>$null
                powercfg /setactive SCHEME_CURRENT *>$null
                Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 1
                return 'Plan Equilibrado restaurado.'
            }
        }
        'hags_gamemode' {
            if ($enable) {
                Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2
                Set-RegDword 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1
                Set-RegDword 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1
                return 'HAGS y Modo de Juego activados (reinicia para aplicar HAGS).'
            } else {
                Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 1
                return 'HAGS desactivado (reinicia para aplicar).'
            }
        }
        'no_gamedvr' {
            if ($enable) {
                Set-RegDword 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
                Set-RegDword 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0
                Set-RegDword 'HKCU:\Software\Microsoft\GameBar' 'UseNexusForGameBarEnabled' 0
                Set-RegDword 'HKCU:\Software\Microsoft\GameBar' 'ShowStartupPanel' 0
                return 'Xbox Game Bar y Game DVR desactivados.'
            } else {
                Set-RegDword 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 1
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 1
                Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name AllowGameDVR -ErrorAction SilentlyContinue
                Set-RegDword 'HKCU:\Software\Microsoft\GameBar' 'UseNexusForGameBarEnabled' 1
                Set-RegDword 'HKCU:\Software\Microsoft\GameBar' 'ShowStartupPanel' 1
                return 'Xbox Game Bar y Game DVR restaurados.'
            }
        }
        'mmcss_priority' {
            $mm = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
            $gm = "$mm\Tasks\Games"
            if ($enable) {
                Set-RegDword $mm 'SystemResponsiveness' 0
                Set-RegDword $mm 'NetworkThrottlingIndex' -1
                Set-RegDword $gm 'GPU Priority' 8
                Set-RegDword $gm 'Priority' 6
                Set-RegString $gm 'Scheduling Category' 'High'
                Set-RegString $gm 'SFIO Priority' 'High'
                Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38
                Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 1
                return 'Prioridad MMCSS, primer plano y sin Power Throttling aplicados.'
            } else {
                Set-RegDword $mm 'SystemResponsiveness' 20
                Set-RegDword $mm 'NetworkThrottlingIndex' 10
                Set-RegDword $gm 'Priority' 2
                Set-RegString $gm 'Scheduling Category' 'Medium'
                Set-RegString $gm 'SFIO Priority' 'Normal'
                Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 2
                Remove-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name PowerThrottlingOff -ErrorAction SilentlyContinue
                return 'Prioridades MMCSS y Power Throttling restaurados.'
            }
        }
        'no_bg_telemetry' {
            if ($enable) {
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SystemPaneSuggestionsEnabled' 0
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SoftLandingEnabled' 0
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' 'SubscribedContent-338389Enabled' 0
                sc.exe stop DiagTrack *>$null
                sc.exe config DiagTrack start= disabled *>$null
                return 'Apps UWP en 2do plano, transparencia y telemetría DiagTrack desactivados.'
            } else {
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 0
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 1
                sc.exe config DiagTrack start= auto *>$null
                sc.exe start DiagTrack *>$null
                return 'Apps en 2do plano, transparencia y telemetría restaurados.'
            }
        }
        'mouse_keys' {
            if ($enable) {
                Set-RegString 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0'
                Set-RegString 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0'
                Set-RegString 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0'
                Set-RegString 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '506'
                Set-RegString 'HKCU:\Control Panel\Accessibility\Keyboard Response' 'Flags' '122'
                Set-RegString 'HKCU:\Control Panel\Accessibility\ToggleKeys' 'Flags' '58'
                return 'Mouse 1:1 sin aceleración y popups de Teclas Especiales bloqueados.'
            } else {
                Set-RegString 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '1'
                Set-RegString 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '6'
                Set-RegString 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '10'
                Set-RegString 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '510'
                Set-RegString 'HKCU:\Control Panel\Accessibility\Keyboard Response' 'Flags' '126'
                Set-RegString 'HKCU:\Control Panel\Accessibility\ToggleKeys' 'Flags' '62'
                return 'Aceleración del mouse y accesibilidad restauradas.'
            }
        }
        'net_gaming' {
            if ($enable) {
                Set-RegDword 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' 'DODownloadMode' 0
                netsh int tcp set global autotuninglevel=normal *>$null
                netsh int tcp set heuristics disabled *>$null
                ipconfig /flushdns *>$null
                return 'Red gaming aplicada (sin P2P Windows Update, TCP optimizado y DNS limpio).'
            } else {
                Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name DODownloadMode -ErrorAction SilentlyContinue
                return 'Política P2P de Delivery Optimization restaurada.'
            }
        }
        'robrun_ifeo' {
            $ifeoPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\ROB RUN.exe\PerfOptions'
            if ($enable) {
                Set-RegDword $ifeoPath 'CpuPriorityClass' 3
                Set-RegDword $ifeoPath 'IoPriority' 3
                return 'Prioridad Alta IFEO configurada para ROB RUN.exe (compatible con EAC).'
            } else {
                Remove-Item 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\ROB RUN.exe' -Recurse -Force -ErrorAction SilentlyContinue
                return 'Prioridad IFEO de ROB RUN.exe eliminada.'
            }
        }
        'robrun_gpu' {
            if ($enable) {
                $sp = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
                if (-not $sp) { $sp = 'C:\Program Files (x86)\Steam' }
                $sp = $sp -replace '/', '\'
                $libs = @($sp)
                $vdf = Join-Path $sp 'steamapps\libraryfolders.vdf'
                if (Test-Path $vdf) {
                    $c = Get-Content $vdf -Raw
                    [regex]::Matches($c, '"path"\s+"([^"]+)"') | ForEach-Object {
                        $libs += ($_.Groups[1].Value -replace '\\\\', '\' -replace '/', '\')
                    }
                }
                $foundExe = $null
                foreach ($l in ($libs | Select-Object -Unique)) {
                    $acf = Join-Path $l 'steamapps\appmanifest_4262460.acf'
                    $dir = 'ROB RUN'
                    if (Test-Path $acf) {
                        $m = [regex]::Match((Get-Content $acf -Raw), '"installdir"\s+"([^"]+)"')
                        if ($m.Success) { $dir = $m.Groups[1].Value }
                    }
                    $exe = Join-Path $l ("steamapps\common\$dir\ROB RUN.exe")
                    if (Test-Path $exe) {
                        $foundExe = $exe
                        Set-RegString 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $exe 'GpuPreference=2;'
                        Set-RegString 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers' $exe '~ HIGHDPIAWARE'
                    }
                }
                if ($foundExe) { return "GPU dedicada y DPI configurados para: $foundExe" }
                return 'No se encontró ROB RUN.exe instalado en Steam en esta PC.'
            } else {
                foreach ($p in @('HKCU:\Software\Microsoft\DirectX\UserGpuPreferences', 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers')) {
                    if (Test-Path $p) {
                        $props = (Get-Item $p).Property | Where-Object { $_ -like '*ROB RUN.exe*' }
                        foreach ($name in $props) { Remove-ItemProperty -Path $p -Name $name -ErrorAction SilentlyContinue }
                    }
                }
                return 'Preferencias de GPU y DPI de ROB RUN.exe eliminadas.'
            }
        }
        'extreme_tweaks' {
            if ($enable) {
                powercfg -h off *>$null
                sc.exe stop SysMain *>$null
                sc.exe config SysMain start= disabled *>$null
                sc.exe stop MapsBroker *>$null
                sc.exe config MapsBroker start= disabled *>$null
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 2
                Set-RegString 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0'
                return 'Modo Extremo aplicado: hibernación off, SysMain/MapsBroker desactivados y efectos visuales en Máximo Rendimiento.'
            } else {
                powercfg -h on *>$null
                sc.exe config SysMain start= auto *>$null
                sc.exe start SysMain *>$null
                sc.exe config MapsBroker start= auto *>$null
                Set-RegDword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 0
                Set-RegString 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '1'
                return 'Ajustes extremos restaurados (hibernación, SysMain y animaciones).'
            }
        }
        'robrun_potato' {
            $robSettingsDir = "$env:USERPROFILE\AppData\LocalLow\Kefir\ROB RUN\settings"
            $dat = if (Test-Path $robSettingsDir) { Get-ChildItem -Path $robSettingsDir -Filter 'settings_steam_4262460_*.dat' -ErrorAction SilentlyContinue | Select-Object -First 1 } else { $null }
            if (-not $dat) {
                return 'No se encontró el archivo de ajustes de ROB RUN (ábrelo una vez y vuelve a intentar).'
            }
            $bak = "$($dat.FullName).xowtin_backup"
            if ($enable) {
                if (-not (Test-Path $bak)) { Copy-Item $dat.FullName $bak -Force }
                $obj = Get-Content $dat.FullName -Raw | ConvertFrom-Json
                $obj.setting_quality = 'custom'
                $obj.global_texture_mipmap_limit = 3
                $obj.anisotropic_filtering = 0
                $obj.lod_bias_setting = 0.4
                $obj.streaming_mipmaps_memory_budget_v2 = 256
                $obj.motion_blur_setting = $false
                $obj.cast_shadow_setting = 'disabled'
                $obj.anti_aliasing_mode_id_setting = 'disabled'
                $obj.settings_grass = 'low'
                $obj.grass_vibile_distance_factor_setting = 'low'
                $obj.settings_water = 'minimum'
                $obj.renderers_culling_preset_id_setting = 'low'
                $json = $obj | ConvertTo-Json -Depth 10 -Compress
                [System.IO.File]::WriteAllText($dat.FullName, $json, (New-Object System.Text.UTF8Encoding($false)))
                return 'Modo Potato (Texturas al Mínimo 1/8) aplicado en ROB RUN: mipmap=3, budget=256MB, LOD=0.4 y sin sombras/blur/AA (Render Scale intacto).'
            } else {
                if (Test-Path $bak) {
                    Copy-Item $bak $dat.FullName -Force
                    return 'Configuración gráfica original de ROB RUN restaurada desde el respaldo.'
                }
                $obj = Get-Content $dat.FullName -Raw | ConvertFrom-Json
                $obj.global_texture_mipmap_limit = 1
                $obj.anisotropic_filtering = 2
                $obj.lod_bias_setting = 0.7
                $obj.streaming_mipmaps_memory_budget_v2 = 2048
                $json = $obj | ConvertTo-Json -Depth 10 -Compress
                [System.IO.File]::WriteAllText($dat.FullName, $json, (New-Object System.Text.UTF8Encoding($false)))
                return 'Modo Potato desactivado en ROB RUN.'
            }
        }
    }
    return 'Opción desconocida.'
}

function Run-OneAction($id) {
    switch ($id) {
        'clean_temp' {
            fsutil behavior set disablelastaccess 1 *>$null
            Remove-Item "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item "$env:SystemRoot\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
            return 'Temporales limpiados y NTFS disablelastaccess activado.'
        }
        'clean_robrun_logs' {
            $logDir = "$env:USERPROFILE\AppData\LocalLow\Kefir\ROB RUN"
            Remove-Item "$logDir\Player.log" -Force -ErrorAction SilentlyContinue
            Remove-Item "$logDir\Player-prev.log" -Force -ErrorAction SilentlyContinue
            return 'Logs antiguos de ROB RUN limpiados (datos y config intactos).'
        }
        'launch_robrun' {
            Start-Process 'steam://rungameid/4262460'
            return 'Abriendo ROB RUN por Steam (App ID 4262460)...'
        }
        'launch_robrun_potato' {
            Start-Process 'steam://rungameid/4262460//-screen-width 1024 -screen-height 576 -window-mode exclusive'
            return 'Abriendo ROB RUN en Modo Ultra-Bajo (1024x576 Pantalla Exclusiva)...'
        }
        'launch_arcraiders' {
            Start-Process 'steam://rungameid/1808500'
            return 'Abriendo ARC Raiders por Steam (App ID 1808500)...'
        }
        'launch_thefinals' {
            Start-Process 'steam://rungameid/2073850'
            return 'Abriendo THE FINALS por Steam (App ID 2073850)...'
        }
        'launch_cs2' {
            Start-Process 'steam://rungameid/730'
            return 'Abriendo Counter-Strike 2 por Steam (App ID 730)...'
        }
        'launch_fortnite' {
            Start-Process 'com.epicgames.launcher://apps/Fortnite?action=launch&silent=true'
            return 'Abriendo Fortnite por Epic Games Launcher...'
        }
        'clean_roblox_logs' {
            Remove-Item "$env:LOCALAPPDATA\Roblox\logs\*" -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item "$env:TEMP\Roblox\*" -Recurse -Force -ErrorAction SilentlyContinue
            return 'Logs y caché temporal de Roblox limpiados (sesión intacta).'
        }
        'launch_roblox' {
            $rbx = Find-GameExe 'RobloxPlayerBeta.exe'
            if ($rbx) {
                $launcher = Join-Path (Split-Path $rbx -Parent) 'RobloxPlayerLauncher.exe'
                if (Test-Path $launcher) { Start-Process $launcher } else { Start-Process $rbx }
                return "Abriendo Roblox ($rbx)..."
            }
            Start-Process 'https://www.roblox.com/home'
            return 'No se encontró RobloxPlayerBeta.exe local; abriendo roblox.com...'
        }
        'apply_all' {
            Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction SilentlyContinue
            Checkpoint-Computer -Description 'Antes de Discord Gaming Hub' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction SilentlyContinue
            foreach ($k in @('power_plan','hags_gamemode','no_gamedvr','mmcss_priority','no_bg_telemetry','mouse_keys','net_gaming','robrun_ifeo','robrun_gpu')) {
                [void](Apply-Toggle $k $true)
            }
            [void](Run-OneAction 'clean_temp')
            [void](Run-OneAction 'clean_robrun_logs')
            return 'Todas las optimizaciones aplicadas. Reinicia la PC para aplicar HAGS y energía.'
        }
        'restore_all' {
            foreach ($k in @('power_plan','hags_gamemode','no_gamedvr','mmcss_priority','no_bg_telemetry','mouse_keys','net_gaming','extreme_tweaks','robrun_ifeo','robrun_gpu')) {
                [void](Apply-Toggle $k $false)
            }
            fsutil behavior set disablelastaccess 2 *>$null
            return 'Todos los ajustes restaurados a valores de fábrica.'
        }
    }
    return 'Acción completada.'
}

# Start HTTP listener
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($url)
$listener.Start()

# Launch Chrome or Edge in frameless --app mode (fallback to default browser)
if (-not $NoBrowser) {
    $chromePaths = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
    )
    $browser = $chromePaths | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($browser) {
        Start-Process -FilePath $browser -ArgumentList "--app=$url --window-size=1080,720"
    } else {
        Start-Process $url
    }
}

# Request loop
$running = $true
while ($running -and $listener.IsListening) {
    $ctx = $listener.GetContext()
    $req = $ctx.Request
    $resp = $ctx.Response
    $resp.Headers.Add('Cache-Control', 'no-store, no-cache, must-revalidate')

    try {
        if ($req.HttpMethod -eq 'GET' -and $req.Url.AbsolutePath -eq '/') {
            $bytes = [System.IO.File]::ReadAllBytes($htmlPath)
            $resp.ContentType = 'text/html; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'GET' -and $req.Url.AbsolutePath -eq '/api/status') {
            $payload = @{ isAdmin = $isAdmin; states = (Get-LiveStates); saturation = $script:satPercent; keepSat = $script:satKeep } | ConvertTo-Json -Depth 4
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
            $resp.ContentType = 'application/json; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/api/toggle') {
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $body = $reader.ReadToEnd() | ConvertFrom-Json
            $msg = Apply-Toggle $body.id ([bool]$body.enable)
            $payload = @{ ok = $true; message = $msg; states = (Get-LiveStates) } | ConvertTo-Json -Depth 4
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
            $resp.ContentType = 'application/json; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/api/action') {
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $body = $reader.ReadToEnd() | ConvertFrom-Json
            $msg = Run-OneAction $body.id
            $payload = @{ ok = $true; message = $msg; states = (Get-LiveStates) } | ConvertTo-Json -Depth 4
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
            $resp.ContentType = 'application/json; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/api/windows-profile') {
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $body = $reader.ReadToEnd() | ConvertFrom-Json
            $lvl = [string]$body.level
            Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction SilentlyContinue
            Checkpoint-Computer -Description "XowTin Perfil $lvl" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction SilentlyContinue
            if ($lvl -eq 'medium') {
                foreach ($k in @('power_plan','hags_gamemode','no_gamedvr','mouse_keys')) { [void](Apply-Toggle $k $true) }
                [void](Run-OneAction 'clean_temp')
                $msg = 'Perfil MEDIO aplicado (seguro y estable).'
            } elseif ($lvl -eq 'hard') {
                foreach ($k in @('power_plan','hags_gamemode','no_gamedvr','mouse_keys','mmcss_priority','no_bg_telemetry','net_gaming')) { [void](Apply-Toggle $k $true) }
                [void](Run-OneAction 'clean_temp')
                $msg = 'Perfil HARD aplicado (recomendado para gaming competitivo).'
            } elseif ($lvl -eq 'extreme') {
                foreach ($k in @('power_plan','hags_gamemode','no_gamedvr','mouse_keys','mmcss_priority','no_bg_telemetry','net_gaming','extreme_tweaks')) { [void](Apply-Toggle $k $true) }
                [void](Run-OneAction 'clean_temp')
                $msg = 'Perfil EXTREMO aplicado (máximo rendimiento; reinicia la PC).'
            } else {
                $msg = 'Perfil no reconocido.'
            }
            $payload = @{ ok = $true; message = $msg; states = (Get-LiveStates) } | ConvertTo-Json -Depth 4
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
            $resp.ContentType = 'application/json; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/api/game-fso') {
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $body = $reader.ReadToEnd() | ConvertFrom-Json
            $exeName = [System.IO.Path]::GetFileName([string]$body.exe).Trim()
            $enable = [bool]$body.enable
            $fsoPath = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
            $foundExe = Find-GameExe $exeName
            if ($foundExe) {
                $val = if ($enable) { '~ HIGHDPIAWARE DISABLEDXMAXIMIZEDWINDOWEDMODE' } else { '~ HIGHDPIAWARE' }
                Set-RegString $fsoPath $foundExe $val
                $msg = if ($enable) { "Optimizaciones de pantalla completa (FSO) desactivadas para $exeName." } else { "FSO restaurado para $exeName." }
                $ok = $true
            } else {
                $msg = "No se encontró $exeName instalado en esta PC."
                $ok = $false
            }
            $payload = @{ ok = $ok; message = $msg; states = (Get-LiveStates) } | ConvertTo-Json -Depth 4
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
            $resp.ContentType = 'application/json; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/api/game-gpu') {
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $body = $reader.ReadToEnd() | ConvertFrom-Json
            $exeName = [System.IO.Path]::GetFileName([string]$body.exe).Trim()
            $enable = [bool]$body.enable
            if (-not $exeName -or -not ($exeName -match '\.exe$')) {
                $payload = @{ ok = $false; message = 'Ejecutable inválido.' } | ConvertTo-Json
            } elseif (-not $enable) {
                foreach ($p in @('HKCU:\Software\Microsoft\DirectX\UserGpuPreferences', 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers')) {
                    if (Test-Path $p) {
                        $props = (Get-Item $p).Property | Where-Object { $_ -like "*$exeName*" }
                        foreach ($name in $props) { Remove-ItemProperty -Path $p -Name $name -ErrorAction SilentlyContinue }
                    }
                }
                $payload = @{ ok = $true; message = "Preferencias de GPU y DPI eliminadas para $exeName."; states = (Get-LiveStates) } | ConvertTo-Json -Depth 4
            } else {
                $foundExe = Find-GameExe $exeName
                if ($foundExe) {
                    Set-RegString 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' $foundExe 'GpuPreference=2;'
                    Set-RegString 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers' $foundExe '~ HIGHDPIAWARE'
                    $msg = "GPU dedicada y DPI configurados para: $foundExe"
                } else {
                    $msg = "No se encontró $exeName instalado en esta PC."
                }
                $payload = @{ ok = [bool]$foundExe; message = $msg; states = (Get-LiveStates) } | ConvertTo-Json -Depth 4
            }
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
            $resp.ContentType = 'application/json; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/api/custom-game') {
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $body = $reader.ReadToEnd() | ConvertFrom-Json
            $exeName = [System.IO.Path]::GetFileName([string]$body.exe).Trim()
            if (-not $exeName -or -not ($exeName -match '\.exe$')) {
                $payload = @{ ok = $false; message = 'Escribe un nombre válido terminado en .exe (ej: TombRaider.exe).' } | ConvertTo-Json
            } else {
                $ifeoPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$exeName\PerfOptions"
                if ([bool]$body.enable) {
                    Set-RegDword $ifeoPath 'CpuPriorityClass' 3
                    Set-RegDword $ifeoPath 'IoPriority' 3
                    $msg = "Prioridad Alta (CPU y E/S) activada para $exeName."
                } else {
                    Remove-Item "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$exeName" -Recurse -Force -ErrorAction SilentlyContinue
                    $msg = "Prioridad IFEO eliminada para $exeName."
                }
                $payload = @{ ok = $true; message = $msg } | ConvertTo-Json
            }
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
            $resp.ContentType = 'application/json; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/api/saturation') {
            $reader = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8)
            $body = $reader.ReadToEnd() | ConvertFrom-Json
            if ($null -ne $body.keepOnClose) { $script:satKeep = [bool]$body.keepOnClose }
            $pct = if ($null -ne $body.percent) { [int]$body.percent } else { $script:satPercent }
            $ok = Set-MonitorSaturation $pct
            $msg = if ($ok) { "Saturación del monitor ajustada a $script:satPercent%." } else { 'No se pudo inicializar el control de color (Magnification.dll).' }
            $payload = @{ ok = $ok; message = $msg; saturation = $script:satPercent; keepSat = $script:satKeep } | ConvertTo-Json
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
            $resp.ContentType = 'application/json; charset=utf-8'
            $resp.ContentLength64 = $bytes.Length
            $resp.OutputStream.Write($bytes, 0, $bytes.Length)
        }
        elseif ($req.HttpMethod -eq 'POST' -and $req.Url.AbsolutePath -eq '/api/shutdown') {
            $resp.StatusCode = 200
            $running = $false
        }
        else {
            $resp.StatusCode = 404
        }
    }
    catch {
        $err = @{ ok = $false; message = $_.Exception.Message } | ConvertTo-Json
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($err)
        $resp.ContentType = 'application/json; charset=utf-8'
        $resp.ContentLength64 = $bytes.Length
        $resp.OutputStream.Write($bytes, 0, $bytes.Length)
    }
    finally {
        $resp.Close()
    }
}

$listener.Stop()
$listener.Close()

# Keep monitor saturation active in background if requested and != 100%
if ($script:magInited -and $script:satKeep -and $script:satPercent -ne 100) {
    $createdNew = $false
    $stopEv = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, 'Local\XowTinSatStop', [ref]$createdNew)
    if ($stopEv) {
        [void]$stopEv.WaitOne()
        $stopEv.Dispose()
    }
}
if ($script:magInited) {
    [void][WinMag]::MagUninitialize()
}
