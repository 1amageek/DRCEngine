# Generated DRC input accuracy

The built-in Sky130 Metal1 correlation profile must represent every active
distance, half-width and area on its exported coordinate lattice. Preserve
the physical polygons, 5 nm manufacturing grid, rule values and expected
native and independent rule IDs. Preserve user supplied files and profiles.
Unrepresentable user inputs remain subject to the existing exact DRC checks.

Verify native clean and failing GDS layouts through the public corpus runner,
then check all six unchanged width, spacing and area cases against Magic.
These observations cover the named profile and cases only. This change is
a stateless selection of database units before serialization.

## Sky130 metal rule correlation

For generated fixtures, the resolved technology supplies the export scale
whether selected by name or file. Only generated documents acquire this
scale. Existing layouts and user profiles are read unchanged. Preserve
explicit decoding failures and exact-grid rejection.

Bind the Metal2 minimum area to 67,600 nm² (Sky130A Magic deck met2.6,
open_pdks c6d73a35f524070e85faff4a6a9eef49553ebc2b). A 260 × 260 nm
rectangle must pass, and 255 × 260 nm must fail with only the area rule.
Use the public runner to compare the same GDS with independent backends.

| Input | Required checks |
| --- | --- |
| MET1 through MET5 | Clean and violating width, spacing and area pairs |
| MET1 through MET4 | Clean and violating wide spacing pairs |
| External profile | Resolve relative to its corpus and use the declared scale for export |
| Magic regression | Preserve the original expected decisions and IDs separately |

Each pair requires the native rule and corresponding deck ID on failure,
empty IDs on success, and both backends completing in budget. This checks
specific geometries and rules only. Attached spacing, angles, cut rules,
marker correspondence and process qualification have separate requirements.
