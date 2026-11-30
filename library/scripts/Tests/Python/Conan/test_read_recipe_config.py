import yaml


def write_config(path, versions):
	config = { "versions": { v: { "folder": f } for v, f in versions.items() } }
	with open(path, "w") as file:
		yaml.safe_dump(config, file)

	return path


def test_get_folder_prints_version_folder(tmp_path, run_script):
	config_path = write_config(tmp_path / "config.yml", { "1.0.0": "all", "2.0.0": "v2" })

	result = run_script("read_recipe_config.py",
		"--config", config_path,
		"--version", "2.0.0",
		"--get-folder")

	assert result.stdout.strip() == "v2"

def test_without_get_folder_prints_nothing(tmp_path, run_script):
	config_path = write_config(tmp_path / "config.yml", { "1.0.0": "all" })

	result = run_script("read_recipe_config.py",
		"--config", config_path,
		"--version", "1.0.0")

	assert result.stdout == ""

def test_unknown_version_fails(tmp_path, run_script):
	config_path = write_config(tmp_path / "config.yml", { "1.0.0": "all" })

	result = run_script("read_recipe_config.py",
		"--config", config_path,
		"--version", "9.9.9",
		"--get-folder",
		check=False)

	assert result.returncode != 0
	assert "Version '9.9.9' has not been defined" in result.stderr
	assert result.stdout == ""
