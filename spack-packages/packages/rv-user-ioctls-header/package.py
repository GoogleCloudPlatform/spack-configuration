# Copyright Spack Project Developers. See COPYRIGHT file for details.
#
# SPDX-License-Identifier: (Apache-2.0 OR MIT)

from spack.package import *


class RvUserIoctlsHeader(Package):
    homepage = "https://github.com/intel/iefs-kernel-updates"
    url = "https://raw.githubusercontent.com/intel/iefs-kernel-updates/refs/tags/v12.1.0.1/include/uapi/rdma/rv_user_ioctls.h"

    license("(GPL-2.0-only WITH Linux-syscall-note) OR BSD-3-Clause")

    version(
        "12.1.0.1",
        sha256="731fa37e20d87cbd10add94a79607ef36c759f40cf698cd09e092adf4c4e195c",
        url="https://raw.githubusercontent.com/intel/iefs-kernel-updates/refs/tags/v12.1.0.1/include/uapi/rdma/rv_user_ioctls.h",
        expand=False,
        preferred=True,
    )
    version(
        "12.1",
        sha256="59978b55f2cd635f97da92aff336e86a832157414eb93e0f55daf3a795f46c58",
        url="https://raw.githubusercontent.com/intel/iefs-kernel-updates/refs/tags/v12.1.0.0/include/uapi/rdma/rv_user_ioctls.h",
        expand=False,
    )

    def install(self, spec, prefix):
        mkdirp(prefix.include.rdma)
        install("rv_user_ioctls.h", prefix.include.rdma)
        symlink(
            join_path("rdma", "rv_user_ioctls.h"),
            join_path(prefix.include, "rv_user_ioctls.h"),
        )
