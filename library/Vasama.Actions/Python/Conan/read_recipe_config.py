#!/usr/bin/env python3

import argparse
import sys
import yaml

if __name__ == "__main__":
	parser = argparse.ArgumentParser()

	parser.add_argument('--config', required=True)
	parser.add_argument('--version', required=True)

	parser.add_argument('--get-folder', action="store_true")

	args = parser.parse_args()


	with open(args.config, "r") as file:
		config = yaml.safe_load(file)

	if args.version not in config["versions"]:
		print(f"Version '{args.version}' has not been defined", file=sys.stderr)
		sys.exit(1)

	version_config = config["versions"][args.version]

	if args.get_folder:
		print(version_config["folder"])
