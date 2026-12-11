Documentation
=============

* Create a virtual environment::

    virtualenv -p python3.12 venv

* Source the virtual environment::

    source venv/bin/activate

* Install all required packages::

    pip install -r requirements.txt

* Build the documentation::

    make html

* Open the documentation::

     firefox build/html/index.html

GitHub releases
---------------

Prepare a version bump in ``phytec_eeprom_flashtool/src/__init__.py`` and
commit it on an up-to-date ``main``. Activate the documentation environment
above and install ``make``, ``latexmk`` and a TeX distribution with pdfLaTeX
and the Charter, Lato and Inconsolata fonts. Run from the repository root::

    scripts/release.sh --build-only v3.5.0

The PDF, which includes the specification, is written to
``docs/build/releases/v3.5.0/phytec-eeprom-flashtool.pdf``. Preview it before
publishing. Publishing also needs GitHub SSH access and a current ``gh`` CLI
authenticated with dev workflow and public release permissions::

    scripts/release.sh --publish v3.5.0

The script builds from the committed tree, pushes ``main`` and an annotated
version tag to the dev repo, waits for ``publish.yml`` to mirror them, and
creates the public release with the PDF. To prepend written release notes to
GitHub's generated changelog, pass ``--notes-file FILE``.

If the sync fails, check the dev repo's Actions logs and rerun from the same
commit after fixing the issue. If the script reports an existing release,
inspect it on GitHub before making any changes: a failed upload can leave a
draft. The script does not replace existing tags, releases, or assets.
