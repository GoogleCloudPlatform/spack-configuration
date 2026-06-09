The Google Spack Configuration repository contains artifacts to reduce the
effort in setting up a functioning Spack based software stack on Google Cloud's
infrastructure.

Provided are:

 - `setup.sh` - A bash script to help install and configure Spack
 - `spack-packages/` - A directory containing Google provided Spack package definitions
 - `image_configurations/` - A directory containing Spack configuration files for specific VM images on Google Cloud
 - `vm_configurations/` - A directory containing Spack configuration files for specific VM architectures.

Usage
-----

It is recommended to begin with the `setup.sh` script, which will help install
and configure Spack on your system. You can easily download and run it using `curl`.

By default, the script will install everything into `/apps`. If you are running as a normal user without elevated privileges, you should pass a writable base directory as a positional argument:

```bash
curl -sL https://raw.githubusercontent.com/GoogleCloudPlatform/spack-configuration/main/setup.sh | bash -s -- /path/to/install/dir
```

An advanced way of using the artifacts contained in this repository is to
manually apply the relevant artifacts to your Spack installation.

Community
---------

Google's Spack Configuration repository is an open-source project. Questions,
discussions, bug reports, and contributions are all welcome from anyone.

To provide a contribution, please submit a pull request to the  to the
repository. Someone from the maintainer team will review your pull request.

Code of Conduct
------------------------

Please note that this repository has a
[**Code of Conduct**](.github/CODE_OF_CONDUCT.md). By participating in
the community, you agree to abide by its rules.

Authors
----------------
Many thanks go to this project's contributory [contributors](https://github.com/GoogleCloudPlatform/ramble/graphs/contributors).

License
----------------

This software is distributed under the terms of both the MIT license and the
Apache License (Version 2.0).

See LICENSE for details.

SPDX-License-Identifier: (Apache-2.0 OR MIT)
