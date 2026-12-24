#!/usr/bin/env python3

import argparse
import json

import numpy as np
from tqdm import tqdm


PIXELID_TO_UNIQUEID = {}


def load_pixel_map():
    global PIXELID_TO_UNIQUEID
    path = '/pscratch/sd/m/mkramer/tmp/pixelid_to_uniqueid_ndlar.json'
    with open(path) as f:
        table = json.load(f)
        PIXELID_TO_UNIQUEID  = {int(k): v for k, v in table.items()}


def pedestals_npz_to_json(npz_prefix, out_path):
    """Convert from a collection of larnd-sim npz files to an ndlar_flow json
    file.
    """
    result = {}
    for imod in tqdm(range(35)):
        npz_file = f'{npz_prefix}.{imod}.npz'
        # print(f'Reading pedestals from {npz_file}')
        with np.load(npz_file) as f:
            pixelids, pedestals = f['keys'][:], f['values'][:]
        for pixel_id, pedestal in zip(pixelids, pedestals):
            unique_id = PIXELID_TO_UNIQUEID[int(pixel_id)]
            result[unique_id] = {'pedestal_mv': pedestal}
    with open(out_path, "w") as f:
        json.dump(result, f, indent=2)
    print(f'Wrote pedestals to {out_path}')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('npz_prefix')
    ap.add_argument('out_path')
    args = ap.parse_args()

    load_pixel_map()
    pedestals_npz_to_json(args.npz_prefix, args.out_path)


if __name__ == '__main__':
    main()
