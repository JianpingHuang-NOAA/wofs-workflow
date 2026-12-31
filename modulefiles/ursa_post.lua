whatis("WoFS POST Conda bootstrap on Ursa")
load("rdhpcs-conda/" .. (os.getenv("post_conda_ver") or "25.11.0"))
setenv("PYTHONNOUSERSITE", "1")
