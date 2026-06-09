# Copyright Spack Project Developers. See COPYRIGHT file for details.
#
# SPDX-License-Identifier: (Apache-2.0 OR MIT)

import os

from spack.package import *


class RvUserIoctlsHeader(Package):
    homepage = "https://github.com/intel/iefs-kernel-updates/blob/hpc-eth-12_1/include/uapi/rdma/rv_user_ioctls.h"
    url = "https://raw.githubusercontent.com/intel/iefs-kernel-updates/refs/heads/hpc-eth-12_1_0_1/include/uapi/rdma/rv_user_ioctls.h"

    version("main", url="https://raw.githubusercontent.com/intel/iefs-kernel-updates/refs/heads/master/include/uapi/rdma/rv_user_ioctls.h",  expand=False)
    version("12.1.0.1", url="https://raw.githubusercontent.com/intel/iefs-kernel-updates/refs/heads/hpc-eth-12_1_0_1/include/uapi/rdma/rv_user_ioctls.h", sha256="731fa37e20d87cbd10add94a79607ef36c759f40cf698cd09e092adf4c4e195c", expand=False, preferred=True)
    version("12.1", url="https://raw.githubusercontent.com/intel/iefs-kernel-updates/refs/heads/hpc-eth-12_1/include/uapi/rdma/rv_user_ioctls.h", sha256="59978b55f2cd635f97da92aff336e86a832157414eb93e0f55daf3a795f46c58", expand=False)

    def install(self, spec, prefix):
        mkdirp(os.path.join(prefix.include, "rdma"))
        install("rv_user_ioctls.h", os.path.join(prefix.include, "rv_user_ioctls.h"))
        install("rv_user_ioctls.h", os.path.join(prefix.include, "rdma", "rv_user_ioctls.h"))

