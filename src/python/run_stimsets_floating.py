#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
run_stimsets_floating.py

Runs OSS-DBS's StimSets pipeline (ossdbs.main.main_run) but with each
contact's unit solution computed as a FLOATING, CURRENT-CONTROLLED contact
(Floating=True, Current[A]=1.0) instead of the shipped implementation's
fixed-voltage/Dirichlet contact (Floating=False, Voltage[V]=1.0).

Why: our production (non-StimSets) pipeline -- and, per PAM_over_diams.m,
the training data itself -- always uses floating, current-controlled
contacts (confirmed directly from generated oss-dbs_parameters.json files).
The shipped run_stim_sets() (ossdbs/api.py) uses fixed-voltage unit solves
instead, a genuinely different boundary condition, which we measured causes
a systematic +3% to +20% probability overestimate vs. the standard solve
across 4 patients (same setting, 3mA/contact1).

This does NOT modify the installed ossdbs package on disk. It monkey-patches
the `run_stim_sets` name inside the already-imported `ossdbs.main` module at
runtime (Python resolves that name against ossdbs.main's own module globals
at call time, so rebinding it here before calling main_run redirects the
call without touching any .py file). Mesh-sharing/hp-refinement/output-path
structure is otherwise IDENTICAL to the original -- only the per-contact
boundary-condition values differ.

Usage: run_stimsets_floating.py <input_dictionary.json> [--loglevel N]
"""

import argparse
import logging
import json
import os
import sys

import numpy as np
import ngsolve

import ossdbs.main as ossdbs_main
from ossdbs import log_to_file, set_logger
from ossdbs.api import generate_point_models, prepare_volume_conductor_model

_logger = logging.getLogger(__name__)


def run_stim_sets_floating(settings, geometry, conductivity, solver, frequency_domain_signal):
    """Same structure as ossdbs.api.run_stim_sets, but each contact's unit
    solution uses Floating=True, Current[A]=1.0 instead of
    Floating=False, Voltage[V]=1.0."""
    _logger.info("Run StimSets volume conductor model (FLOATING/current-controlled unit solves)")

    out_of_core = settings["OutOfCore"]
    if not frequency_domain_signal.current_controlled:
        _logger.warning(
            "StimSets requires current-controlled stimulation"
            ", thus the setting was switched on"
        )
    export_vtk = settings["ExportVTK"]
    export_frequency = None
    activation_threshold = settings["ActivationThresholdVTA[V-per-m]"]
    point_models = generate_point_models(settings)

    ground_contact = None
    for contact in geometry.contacts:
        if np.isclose(contact.current, -1) and contact.active:
            ground_contact = contact.name
            _logger.info(f"Will skip ground contact {contact.name}")
    if ground_contact is None:
        raise ValueError(
            "No ground contact set. Choose one active contact with current -1."
        )
    for contact in geometry.contacts:
        if contact.name == ground_contact:
            continue
        for upd_contact in geometry.contacts:
            contact_idx = geometry.get_contact_index(upd_contact.name)
            geometry.update_contact(contact_idx, {"Voltage[V]": 0.0})
            if upd_contact.name == ground_contact:
                continue
            active = False
            floating = True
            current = 0.0
            if contact.name == upd_contact.name:
                # KEY CHANGE vs. the shipped run_stim_sets: keep this
                # contact FLOATING and prescribe its CURRENT, instead of
                # switching to a fixed-voltage (Floating=False, Active=True,
                # Voltage=1.0) Dirichlet condition. Matches the boundary
                # condition our production/training path actually uses for
                # the active contact (confirmed via generated JSONs:
                # Active=0, Floating=1, Current_A_ prescribed, Voltage_V_
                # unused/0). NOTE: `Active` and `Floating` are mutually
                # exclusive in this framework's own contact-role model
                # (contacts.py::check_contact raises "multiple roles" if
                # both are set) -- Active means fixed-voltage/Dirichlet,
                # Floating means current-controlled. So `active` MUST stay
                # False here; only `current` changes.
                floating = True
                current = 1.0
            geometry.update_contact(
                contact_idx,
                {
                    "Floating": floating,
                    "Active": active,
                    "Current[A]": current,
                },
            )
        volume_conductor = prepare_volume_conductor_model(
            settings, geometry, conductivity, solver
        )
        volume_conductor.apply_hp_and_update_space()
        _logger.info(f"Running with contacts:\n{volume_conductor.contacts}")

        volume_conductor.output_path = settings["OutputPath"] + contact.name
        vcm_timings = volume_conductor.run_full_analysis(
            frequency_domain_signal,
            export_vtk=export_vtk,
            point_models=point_models,
            activation_threshold=activation_threshold,
            out_of_core=out_of_core,
            export_frequency=export_frequency,
            adaptive_mesh_refinement_settings=settings["Mesh"]["AdaptiveMeshRefinement"],
        )
        _logger.info(f"Timing for contact {contact.name}: {vcm_timings}")


def main():
    parser = argparse.ArgumentParser(prog="run_stimsets_floating")
    parser.add_argument("--loglevel", type=int, default=logging.INFO)
    parser.add_argument("input_dictionary", type=str)
    args = parser.parse_args()

    set_logger(level=args.loglevel)
    _logger.info(f"Loading settings from {args.input_dictionary}")
    with open(args.input_dictionary) as f:
        input_settings = json.load(f)
    input_settings["StimulationFolder"] = os.path.dirname(
        os.path.abspath(args.input_dictionary)
    )

    # Monkey-patch: rebind the name `run_stim_sets` inside ossdbs.main's own
    # module namespace. main_run()'s body calls `run_stim_sets(...)`, which
    # Python resolves against ossdbs.main's globals at CALL time -- this
    # redirects that call to our floating-contact version without touching
    # ossdbs/api.py or ossdbs/main.py on disk.
    ossdbs_main.run_stim_sets = run_stim_sets_floating

    try:
        ossdbs_main.main_run(input_settings)
    finally:
        for handler in logging.getLogger("ossdbs").handlers:
            try:
                handler.flush()
            except Exception:
                pass
        logging.shutdown()


if __name__ == "__main__":
    main()
