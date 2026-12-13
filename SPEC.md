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
