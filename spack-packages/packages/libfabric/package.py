# Copyright 2026 Google's Spack Configuration Authors
#
# Licensed under the Apache License, Version 2.0 <LICENSE-APACHE or
# https://www.apache.org/licenses/LICENSE-2.0> or the MIT license
# <LICENSE-MIT or https://opensource.org/licenses/MIT>, at your
# option. This file may not be copied, modified, or distributed
# except according to those terms.

import os

try:
    import spack.repo
    builtin_libfabric = spack.repo.PATH.get_repo("builtin").get_pkg_class("libfabric")
except (ImportError, AttributeError):
    import spack.pkg.builtin.libfabric as builtin
    builtin_libfabric = builtin.Libfabric

from spack.package import *


class Libfabric(builtin_libfabric):
    """The Open Fabrics Interfaces (OFI) is a framework focused on exporting
    fabric communication services to applications."""

    variant("psm3-rv", default=False, description="Enable RV kernel module support")

    # Backporting from main for versions 2.3.x
    # The CXI provider hardcodes CXIP_FI_VERSION to FI_VERSION(2, 2).
    # Make it match the libfabric we're building
    patch(
        "https://github.com/ofiwg/libfabric/commit/f565852cedc7b6fd3848ed2f11b1dd90ed37be05.patch?full_index=1",
        sha256="da2514252074c350fb5cbdb04f267cf227d0a575902fe6cad355afe1dc7c0102",
        when="@2.3 fabrics=cxi",
    )

    # For version 1.9.0:
    # headers: fix forward-declaration of enum fi_collective_op with C++
    patch(
        "https://github.com/ofiwg/libfabric/commit/2e95b0efd85fa8a3d814128e34ec57ffd357460e.patch?full_index=1",
        sha256="456693e28bb1fc41a0bbb94b97ae054e7d28f81ca94795d7f294243da58c6376",
        when="@1.9.0",
    )

    with when("+psm3-rv"):
        depends_on("rv-user-ioctls-header")
        with when("@2.4.0"):
            patch("rv_user_ioctls_v240.patch")

    # Fix for the inline assembly problem for the Nvidia compilers
    # https://github.com/ofiwg/libfabric/pull/7665
    patch("nvhpc-symver.patch", when="@1.6.0:1.14.0 %nvhpc")

    def configure_args(self):
        args = super(Libfabric, self).configure_args()

        if self.spec.satisfies("+psm3-rv"):
            rv_header_path = os.path.join(
                self.spec["rv-user-ioctls-header"].prefix,
                "include",
            )
            args.append(f"--with-psm3-rv={rv_header_path}")

        return args
