$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing

if (-not ('InterTaxi.ChromaAssetFixer' -as [type])) {
  Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Linq;

namespace InterTaxi {
  public static class ChromaAssetFixer {
    private sealed class ColorBin {
      public int Count;
      public long R, G, B;
      public Color Average { get { return Color.FromArgb((int)(R / Count), (int)(G / Count), (int)(B / Count)); } }
    }

    public static void Convert(string input, string output) {
      using (var source = new Bitmap(input)) {
        int width = source.Width, height = source.Height, count = width * height;
        var histogram = new Dictionary<int, ColorBin>();

        // Learn the checker/key colors from a narrow frame around the image,
        // including all four corners, where the artwork is absent.
        for (int y = 0; y < height; y++) {
          for (int x = 0; x < width; x++) {
            if (x >= 32 && x < width - 32 && y >= 32) continue;
            Color c = source.GetPixel(x, y);
            int hi = Math.Max(c.R, Math.Max(c.G, c.B));
            int lo = Math.Min(c.R, Math.Min(c.G, c.B));
            if (hi - lo > 42 || hi < 55 || lo > 248) continue;
            int bin = ((c.R >> 3) << 10) | ((c.G >> 3) << 5) | (c.B >> 3);
            ColorBin item;
            if (!histogram.TryGetValue(bin, out item)) histogram[bin] = item = new ColorBin();
            item.Count++; item.R += c.R; item.G += c.G; item.B += c.B;
          }
        }

        Color[] keys = histogram.Values.OrderByDescending(v => v.Count).Take(24)
          .Select(v => v.Average).ToArray();
        if (keys.Length == 0) throw new InvalidOperationException("No neutral background colors found at image edges.");

        var background = new bool[count];
        var connected = new bool[count];
        var nearest = new byte[count];
        for (int y = 0; y < height; y++) {
          for (int x = 0; x < width; x++) {
            int i = y * width + x;
            Color c = source.GetPixel(x, y);
            int best = int.MaxValue, keyIndex = 0;
            for (int k = 0; k < keys.Length; k++) {
              int d = Math.Max(Math.Abs(c.R - keys[k].R), Math.Max(Math.Abs(c.G - keys[k].G), Math.Abs(c.B - keys[k].B)));
              if (d < best) { best = d; keyIndex = k; }
            }
            nearest[i] = (byte)keyIndex;
            int max = Math.Max(c.R, Math.Max(c.G, c.B));
            int min = Math.Min(c.R, Math.Min(c.G, c.B));
            background[i] = best <= 130 && max - min <= 45 && max > 60 && max < 238;
          }
        }

        // Keep only key-colored pixels connected to the outside. This protects
        // pale details inside the car/document illustration from being keyed.
        var queue = new int[count]; int head = 0, tail = 0;
        for (int x = 0; x < width; x++) {
          QueueIfBackground(x, background, connected, queue, ref tail);
          QueueIfBackground((height - 1) * width + x, background, connected, queue, ref tail);
        }
        for (int y = 1; y < height - 1; y++) {
          QueueIfBackground(y * width, background, connected, queue, ref tail);
          QueueIfBackground(y * width + width - 1, background, connected, queue, ref tail);
        }
        while (head < tail) {
          int i = queue[head++], x = i % width, y = i / width;
          if (x > 0) QueueIfBackground(i - 1, background, connected, queue, ref tail);
          if (x + 1 < width) QueueIfBackground(i + 1, background, connected, queue, ref tail);
          if (y > 0) QueueIfBackground(i - width, background, connected, queue, ref tail);
          if (y + 1 < height) QueueIfBackground(i + width, background, connected, queue, ref tail);
        }

        using (var result = new Bitmap(width, height, PixelFormat.Format32bppArgb)) {
          for (int y = 0; y < height; y++) {
            for (int x = 0; x < width; x++) {
              int i = y * width + x;
              Color c = source.GetPixel(x, y);
              if (!connected[i]) { result.SetPixel(x, y, Color.FromArgb(c.A, c.R, c.G, c.B)); continue; }
              int maxChannel = Math.Max(c.R, Math.Max(c.G, c.B));
              int minChannel = Math.Min(c.R, Math.Min(c.G, c.B));
              if (maxChannel - minChannel <= 18 && maxChannel < 232) {
                result.SetPixel(x, y, Color.Transparent);
                continue;
              }
              Color key = keys[nearest[i]];
              int distance = Math.Max(Math.Abs(c.R - key.R), Math.Max(Math.Abs(c.G - key.G), Math.Abs(c.B - key.B)));
              double alpha = Math.Max(0.0, Math.Min(1.0, (distance - 18.0) / 20.0));
              int a = (int)Math.Round(c.A * alpha);
              if (a == 0) { result.SetPixel(x, y, Color.Transparent); continue; }

              // Unmix partially covered edge pixels against the detected key
              // color to reduce the gray fringe after alpha is applied.
              double remain = 1.0 - alpha;
              int r = Clamp((int)Math.Round((c.R - key.R * remain) / alpha));
              int g = Clamp((int)Math.Round((c.G - key.G * remain) / alpha));
              int b = Clamp((int)Math.Round((c.B - key.B * remain) / alpha));
              result.SetPixel(x, y, Color.FromArgb(a, r, g, b));
            }
          }
          result.Save(output, ImageFormat.Png);
        }
      }
    }

    private static int Clamp(int x) { return Math.Max(0, Math.Min(255, x)); }
    private static void QueueIfBackground(int i, bool[] background, bool[] connected, int[] queue, ref int tail) {
      if (!background[i] || connected[i]) return;
      connected[i] = true;
      queue[tail++] = i;
    }
  }
}
'@
}

$scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Join-Path (Get-Location).Path 'scripts' }
$root = Split-Path -Parent $scriptRoot
$originalDir = Join-Path $root 'assets/images/originals'
New-Item -ItemType Directory -Force -Path $originalDir | Out-Null

$jobs = @(
  @{ Source = 'assets/iconcar1.png'; Backup = 'iconcar1.png'; Output = 'assets/iconcar1.png' },
  # The supplied empty-state illustration is named notannounceyet.png locally;
  # publish the processed copy under the requested runtime name notannounce.png.
  @{ Source = 'assets/notannounceyet.png'; Backup = 'notannounceyet.png'; Output = 'assets/notannounce.png' }
)

foreach ($job in $jobs) {
  $source = Join-Path $root $job.Source
  $backup = Join-Path $originalDir $job.Backup
  $output = Join-Path $root $job.Output
  if (-not (Test-Path -LiteralPath $source)) { throw "Missing source image: $source" }
  if (-not (Test-Path -LiteralPath $backup)) {
    Copy-Item -LiteralPath $source -Destination $backup
  }
  $temporaryOutput = "$output.chroma.tmp.png"
  [InterTaxi.ChromaAssetFixer]::Convert($backup, $temporaryOutput)
  Move-Item -LiteralPath $temporaryOutput -Destination $output -Force
  Write-Output "Converted $($job.Source) -> $($job.Output); original kept at assets/images/originals/$($job.Backup)"
}
