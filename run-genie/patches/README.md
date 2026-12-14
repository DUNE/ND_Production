# GENIE patches

## `gFNALExptEvGen_fluxswap.patch`

Adds a `--flux-swap "<GFlavorMap config>"` option to `gevgen_fnal` (GENIE 3.04.00,
`src/Apps/gFNALExptEvGen.cxx`). The flux driver is wrapped in a
`genie::flux::GFluxBlender` with a `genie::flux::GFlavorMap`, so neutrino flavors
are remapped as they are thrown, emulating oscillations as the FD does with the
`MixerConfig` fcl parameter of LArSoft's `GENIEHelper`. Without the option the
behaviour is unchanged. The sample is not oscillation-weighted; reweight downstream.

Apply and build, from the GENIE source tree:

```
patch -p1 < gFNALExptEvGen_fluxswap.patch
cd src/Apps
make GENIE_BIN_PATH=<output dir> <output dir>/gevgen_fnal
```

Use `ND_PRODUCTION_FLUX_SWAP` with `run_genie.sh` to pass the option, e.g. the FD
"nue" sample mapping (nu_mu -> nu_e, and the beam nu_e -> nu_tau):

```
export ND_PRODUCTION_FLUX_SWAP="map 12:16 -12:-16 14:12 -14:-12"
```

Config syntax (see `GFlavorMap.h`): `map pdg1:pdg2 ...` maps every neutrino of flavor
pdg1 to pdg2; unnamed flavors are unchanged; `0` removes the neutrino.
`fixedfrac` gives fractional splits.
