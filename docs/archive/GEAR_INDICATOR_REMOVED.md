# Archived current-gear indicator

**Removed from `CarOBDiOS/Sources/CarOBDApp/DashboardView.swift` on 2026-12-11.**

## Reason

The app could not verify a read-only current-gear source for the target
**Hyundai i20 N Line iMT**. Hardware references and professional diagnostic
channels were insufficient to establish an ELM327-readable PID, command,
response layout, scaling, or N/R/1...6 mapping. The previous display was
misleading:

- a missing `Current Gear` value rendered as `N`, which could not be
  distinguished from actual Neutral;
- only `1`, `2`, `3`, ... were displayed; Reverse `R`, Park, unknown, and invalid
  values were not represented correctly;
- the shift dots were a hard-coded **6-forward-gear** rendering driven by the
  same unverified numeric value;
- displaying `N`, a number, or a filled dot did not prove which physical gear
  was engaged.

The original code is preserved here verbatim enough to restore it, and it also
remains in Git history before this removal.

## Original wiring in `primaryOnePlusFourPage`

```swift
let gearNum = Int((customVal(matching: "Current Gear") ?? 0).rounded())
let gearLabel = gearNum <= 0 ? "N" : "\(gearNum)"

let centerTop = nTrackRPMCard(
    rpm: rpm,
    speedText: String(format: "%.0f", speedConv.value),
    speedUnit: speedConv.unit,
    gearLabel: gearLabel,
    gearNum: gearNum
)
```

## Original `nTrackRPMCard` rendering

```swift
private func nTrackRPMCard(
    rpm: Double,
    speedText: String,
    speedUnit: String,
    gearLabel: String,
    gearNum: Int
) -> some View {
    // ... RPM scale, speed ...

    Text(gearLabel)
        .font(CSTheme.headFont(size: 48, weight: .bold))
        .italic()
        .foregroundColor(gearNum > 0 ? accent : titleColor)

    // Vertical 6..1 shift/gear dots
    VStack(spacing: 5) {
        ForEach((1...6).reversed(), id: \.self) { g in
            HStack(spacing: 3) {
                if g == 6 || g == 1 {
                    Text("\(g)")
                        .font(CSTheme.headFont(size: 8.5, weight: .bold))
                        .foregroundColor(titleColor.opacity(0.75))
                }
                Circle()
                    .stroke(titleColor.opacity(0.65), lineWidth: 1)
                    .background(Circle().fill(g <= gearNum ? accent : Color.clear))
                    .frame(width: 7, height: 7)
            }
        }
    }
}
```

In the original, `Text(gearLabel)` and the dots were beside the speed readout.

## Original sensor-demand registration

```swift
case 1:
    // ...
    addCustomMatching(["Engine oil temperature", "Current Gear"])
```

`customVal(matching:)` reads numeric values from matching custom PIDs in
`vm.uiCustomValues`. A custom PID named `Current Gear` is not added by this
dashboard after removal.

## Restoration checklist

Do not simply restore this rendering. First establish a verified read-only
source for the exact vehicle/transmission:

1. Confirm traditional MT vs. iMT vs. DCT, model year, market, and ECU.
2. Obtain Hyundai OEM ODX/CDD, workshop diagnostic data, or a trusted scan-tool
   request log.
3. Verify read-only ECU header, service command, DID/PID, diagnostic session,
   response byte/bit offset, length, endian, scaling, and formula.
4. Verify actual mapping for **N, R, 1...N**, Park if exposed, unknown/no-data,
   and invalid values.
5. Replace `N` fallback with explicit unknown/no-data and add actual Neutral.
6. Add Reverse `R`; adjust shift-dot count from hard-coded six to the actual
   transmission; handle reverse/manual/unknown separately.
7. Re-add `Current Gear` custom PID + `addCustomMatching`, restore rendering, and
   test Neutral, Reverse, every forward gear on the real vehicle.
