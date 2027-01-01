#Requires -Modules Pester

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
}

Describe 'Get-KeeperTreemapLayout' {
    It 'fills the space exactly and gives each value its share of the area' {
        InModuleScope DivergentCortex.Groundskeeper {
            $value = 6, 6, 4, 3, 2, 2, 1
            $layout = @(Get-KeeperTreemapLayout -Value $value -Width 600 -Height 400)
            $layout.Count | Should -Be 7
            $area = 0.0
            foreach ($tile in $layout) { $area += $tile.Width * $tile.Height }
            [Math]::Round($area, 6) | Should -Be 240000
            $total = 24.0
            foreach ($tile in $layout) {
                $share = ($tile.Width * $tile.Height) / 240000
                [Math]::Round($share, 6) | Should -Be ([Math]::Round($value[$tile.Index] / $total, 6))
            }
        }
    }

    It 'keeps every tile inside the space and never overlaps two tiles' {
        InModuleScope DivergentCortex.Groundskeeper {
            $layout = @(Get-KeeperTreemapLayout -Value 50, 30, 20, 9, 8, 7, 3, 1, 1 -Width 100 -Height 100)
            foreach ($tile in $layout) {
                $tile.X | Should -BeGreaterOrEqual -0.0000001
                $tile.Y | Should -BeGreaterOrEqual -0.0000001
                ($tile.X + $tile.Width) | Should -BeLessOrEqual 100.0000001
                ($tile.Y + $tile.Height) | Should -BeLessOrEqual 100.0000001
            }
            for ($a = 0; $a -lt $layout.Count; $a++) {
                for ($b = $a + 1; $b -lt $layout.Count; $b++) {
                    $one = $layout[$a]
                    $two = $layout[$b]
                    $overlapX = [Math]::Min($one.X + $one.Width, $two.X + $two.Width) - [Math]::Max($one.X, $two.X)
                    $overlapY = [Math]::Min($one.Y + $one.Height, $two.Y + $two.Height) - [Math]::Max($one.Y, $two.Y)
                    ($overlapX -gt 0.000001 -and $overlapY -gt 0.000001) | Should -BeFalse
                }
            }
        }
    }

    It 'gives no tile to a zero or negative value and keeps the input index of the others' {
        InModuleScope DivergentCortex.Groundskeeper {
            $layout = @(Get-KeeperTreemapLayout -Value 0, 5, -3, 5)
            $layout.Count | Should -Be 2
            @($layout.Index | Sort-Object) | Should -Be @(1, 3)
        }
    }

    It 'returns nothing for an empty list and one full tile for a single value' {
        InModuleScope DivergentCortex.Groundskeeper {
            @(Get-KeeperTreemapLayout -Value @()).Count | Should -Be 0
            $single = @(Get-KeeperTreemapLayout -Value 7 -Width 80 -Height 40)
            $single.Count | Should -Be 1
            $single[0].Width | Should -Be 80
            $single[0].Height | Should -Be 40
        }
    }
}
