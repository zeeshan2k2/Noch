# Noch icon

The owner selected the orange folded n with a small camera-notch recess on a charcoal rounded-square tile. `app-icon-source.png` is the production source, with transparency outside the tile. The ten PNGs in `Noch/Assets.xcassets/AppIcon.appiconset` are resized exports for macOS. The Settings header reads the bundled application icon.

The built-in imagegen tool prepared the approved reference with this edit prompt:

> Preserve the exact orange folded lowercase n with the camera-notch recess, its shape, orange shading, dark rounded-square tile, scale, composition, and proportions. Only remove the neutral gray outside backdrop and outside drop shadow, leaving genuinely transparent pixels outside the existing rounded-square tile. Keep the tile itself opaque dark charcoal and preserve the orange artwork. Do not redesign, add words, add symbols, or change the palette. Production app-icon source on a square transparent canvas, tile centered with the same margin as the reference. Clean anti-aliased tile edges, no gray halo.

Exports use `sips -z <pixels> <pixels> assets/app-icon-source.png --out <destination>`, with 16, 32, 64, 128, 256, 512 and 1024 pixel sizes as specified by Contents.json.
