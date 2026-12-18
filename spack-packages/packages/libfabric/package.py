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

_GCP_LIBFABRIC_REPO = "https://github.com/GoogleCloudPlatform/libfabric-gcp"
_GCP_VERSIONS = ("2.6.0gcp1.0",)


class Libfabric(builtin_libfabric):
    """The Open Fabrics Interfaces (OFI) is a framework focused on exporting
    fabric communication services to applications."""

    # Google Cloud Libfabric releases hosted at GoogleCloudPlatform/libfabric-gcp
    version(
        "2.6.0gcp1.0",
        sha256="d6a4021c12aff401f97755d1fea2b25a25c50c44a6320c8aa86ea2094708c466",
        url=f"{_GCP_LIBFABRIC_REPO}/archive/refs/tags/v2.6.0gcp1.0.tar.gz",
        preferred=True,
    )

    # Upstream ofiwg/libfabric releases (Spack v1.0.0 builtin stops at 2.2.0)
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

    # GitHub tag archives for libfabric-gcp do not include pre-generated ./configure
    for _ver in _GCP_VERSIONS:
        with when(f"@={_ver}"):
            depends_on("m4", type="build")
            depends_on("autoconf", type="build")
            depends_on("automake", type="build")
            depends_on("libtool", type="build")
    del _ver

    with when("+psm3-rv"):
        depends_on("rdma-core@48.0")
        depends_on("rv-user-ioctls-header@=12.1", when="@:2.4")
        depends_on("rv-user-ioctls-header@12.1.0.1:", when="@2.5:")
        with when("@2.4.0"):
            patch("rv_user_ioctls_v240.patch")

    with when("fabrics=gprov"):
        requires(*[f"@={v}" for v in _GCP_VERSIONS], policy="one_of")
        depends_on("rdma-core@48.0")
        requires("+psm3-rv")
        requires("fabrics=verbs,rxm,psm3")

    # Fix for the inline assembly problem for the Nvidia compilers
    # https://github.com/ofiwg/libfabric/pull/7665
    patch("nvhpc-symver.patch", when="@1.6.0:1.14.0 %nvhpc")

    def _is_gcp_version(self):
        return any(self.spec.satisfies(f"@={v}") for v in _GCP_VERSIONS)

    @property
    def force_autoreconf(self):
        return self._is_gcp_version() or getattr(
            super(Libfabric, self), "force_autoreconf", False
        )

    def flag_handler(self, name, flags):
        flags = list(flags)
        if self._is_gcp_version() and self.spec.satisfies("platform=linux"):
            if not self.spec.satisfies("%nvhpc"):
                if name == "cflags":
                    prefix_flags = []
                    # Preserve libfabric's default symbol visibility when setting CFLAGS
                    if "-fvisibility=hidden" not in flags:
                        prefix_flags.append("-fvisibility=hidden")
                    hardening_cflags = [
                        "-fstack-protector-strong",
                        "-Wformat",
                        "-Wformat-security",
                    ]
                    if self.spec.satisfies("~debug") and not any(
                        "_FORTIFY_SOURCE" in f for f in flags
                    ):
                        hardening_cflags.extend(["-U_FORTIFY_SOURCE", "-D_FORTIFY_SOURCE=2"])
                    for flag in hardening_cflags:
                        if flag not in flags:
                            prefix_flags.append(flag)
                    flags = prefix_flags + flags
                elif name == "ldflags":
                    if "-Wl,-z,relro,-z,now" not in flags and not (
                        "-Wl,-z,relro" in flags and "-Wl,-z,now" in flags
                    ):
                        flags = ["-Wl,-z,relro,-z,now"] + flags
        return (None, None, flags)

    def configure_args(self):
        args = super(Libfabric, self).configure_args()

        # Upstream ofiwg/libfabric releases do not recognize --disable-gprov;
        # keep it on libfabric-gcp releases so disabling gprov is honored.
        if not self._is_gcp_version() and not self.spec.satisfies("fabrics=gprov"):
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
