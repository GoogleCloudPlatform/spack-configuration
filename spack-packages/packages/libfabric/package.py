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

    version("2.6.0", sha256="1ee2ab6eb16462c0fe7a836f9df52b8f12309dfee3f3774aa93a86f521a8e8b1")
    version("2.5.1", sha256="ac34788a52b3e4a3a1ef712ec29bc4261c63dfbd9e5e4d6e202a0c3687be368d")
    version("2.5.0", sha256="276019edca708dc0569cf3064a412e395ba7b1883299781caed120594f850995")
    version("2.4.0", sha256="13f508e1d770c44f872c4117d9bcbfc102dc9d7532d3292455e0e0e5ef7b3bba")
    version("2.3.1", sha256="2e939f17ce4d30a999d0445f741d3055b19dfd894eff70450e23470fe774f35a")
    version("2.3.0", sha256="1d18fce868f8fef68b42fccd1f5df2555369739e8cb7c148532a0529a308eb09")

    fabrics = tuple(builtin_libfabric.fabrics) + (
        ("gprov",) if "gprov" not in builtin_libfabric.fabrics else ()
    )

    variant(
        "fabrics",
        default="sockets,tcp,udp",
        description="A list of enabled fabrics",
        values=fabrics,
        multi=True,
    )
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
        depends_on("rdma-core@48.0")
        depends_on("rv-user-ioctls-header@=12.1", when="@:2.4")
        depends_on("rv-user-ioctls-header@12.1.0.1:", when="@2.5:")
        with when("@2.4.0"):
            patch("rv_user_ioctls_v240.patch")

    with when("fabrics=gprov"):
        requires("@2.6.0", "@2.4.0", policy="one_of")
        patch("0001-add-gprov-provider.patch")
        patch("0002-psm3-check-port-speed-valid.patch")
        patch("0003-gprov-psm3-errchk-timeout.patch")
        patch("0004-gprov-starccm-mode1-autoselect.patch")
        depends_on("rdma-core@48.0")
        depends_on("m4", type="build")
        depends_on("autoconf", type="build")
        depends_on("automake", type="build")
        depends_on("libtool", type="build")
        requires("+psm3-rv")
        requires("fabrics=verbs,rxm,psm3")

    # Fix for the inline assembly problem for the Nvidia compilers
    # https://github.com/ofiwg/libfabric/pull/7665
    patch("nvhpc-symver.patch", when="@1.6.0:1.14.0 %nvhpc")

    @property
    def force_autoreconf(self):
        return self.spec.satisfies("fabrics=gprov") or getattr(
            super(Libfabric, self), "force_autoreconf", False
        )

    def configure_args(self):
        args = super(Libfabric, self).configure_args()

        if not self.spec.satisfies("fabrics=gprov"):
            args = [a for a in args if a != "--disable-gprov"]

        if self.spec.satisfies("+psm3-rv"):
            rv_header_path = os.path.join(
                self.spec["rv-user-ioctls-header"].prefix,
                "include",
            )
            args.append(f"--with-psm3-rv={rv_header_path}")

        return args

    @run_after("install")
    def install_licenses(self):
        license_dir = join_path(self.prefix.share, "licenses", "libfabric")
        mkdirp(license_dir)
        copying = join_path(self.stage.source_path, "COPYING")
        if os.path.exists(copying):
            install(copying, license_dir)
