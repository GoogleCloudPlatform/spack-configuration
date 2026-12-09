# Copyright 2026 Google Spack Configuration Authors
#
# Licensed under the Apache License, Version 2.0 <LICENSE-APACHE or
# https://www.apache.org/licenses/LICENSE-2.0> or the MIT license
# <LICENSE-MIT or https://opensource.org/licenses/MIT>, at your
# option. This file may not be copied, modified, or distributed
# except according to those terms.

import os

try:
    import spack.repo

    builtin_rdma_core = spack.repo.PATH.get_repo("builtin").get_pkg_class("rdma-core")
except (ImportError, AttributeError):
    import spack.pkg.builtin.rdma_core as builtin

    builtin_rdma_core = builtin.RdmaCore

from spack.package import *

# Pinned commit on GoogleCloudPlatform/irdma-idpf-oot branch v2.5.
# Patches are fetched by URL rather than vendored directly so third-party
# GPL-2.0 / Linux-OpenIB Intel OOT provider code remains in its original
# dual-licensed repository.
_IRDMA_OOT_COMMIT = "784416377a05597017565074491d73e17d7a86aa"
_IRDMA_OOT_BASE_URL = (
    "https://raw.githubusercontent.com/GoogleCloudPlatform/irdma-idpf-oot/"
    f"{_IRDMA_OOT_COMMIT}/provider-irdma"
)


class RdmaCore(builtin_rdma_core):
    """RDMA core userspace libraries and daemons"""

    # Explicitly declare both patched versions so they are available on Spack
    # v1.0.0 (whose default builtin repo releases/v2025.07 stops at 57.0 and
    # omits 48.0).
    version("59.0", sha256="e2c169b13b318cdc3b5ff957cd8b6dcc8bdf96dd9c5d42324129c163bb057ce5")
    version("48.0", sha256="78282756a281f12f0c2baedd207d6a16ad6b3ca68b87acddbf085e2f780b4840")

    with when("@48.0"):
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0001-irdma-Replace-upstream-irdma-provider-with-OOT-v2.5.patch",
            sha256="e17c7596aefe421709eb6d70c4ffa4590c1079f1d1bd52a3012078c8970d42b2",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0003-irdma-Add-env-param-to-enable-vendor_err-passthro.patch",
            sha256="3a34b5570235e7cb24d2d1b36b06869b06303af938c75315023fea1c11611167",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0004-irdma-Fix-send-queue-leaks-during-CIE-and-flush-comp.patch",
            sha256="65c545626876d21bdb492b9fae349a6c06d5e9ff7816fdbeaf8191cdd34be910",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0005-irdma-Only-set-CQ-shadow-to-odd-values-to-avoid-tran.patch",
            sha256="8f49168a1006513ac409f9489da7973d6594ab6fdc6784bd1026d2b924cc26c4",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0006-irdma-Always-set-CQ-shadow-if-the-CQ-is-empty-upon-p.patch",
            sha256="deb369403c73cda41910737727c81eae0b3546b354cc8ce967e1e8370a785fcb",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0007-irdma-Add-UD-queue-depth-clamping-support.patch",
            sha256="b8d75b7e45257bd6e13b8deb5ae4295bd1a01dab2c77ae19befbb6441d5f8de0",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0008-irdma-Add-env-param-for-overriding-user-CQ-size.patch",
            sha256="3e35969ddeff456bd27cdb08ce86490ddb65e7bf88c10077f7d248336ef7161a",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0009-irdma-Avoid-CQ-sizes-of-exactly-1-page.patch",
            sha256="a1af65bc53a65ebe2824268dad4d903a691539b24fa24822f1292ae53b830fa5",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0010-irdma-Add-support-for-shared-UD-credit-pool.patch",
            sha256="2300aadc0b2c09501888c56f7c97d4884c1b5186c8af3573e2d65d7e1affdc67",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0011-irdma-Change-default-shared-credits-value-to-64.patch",
            sha256="1815de349599850a51707e9f9263c95658971fc00f204e109ad05b5db90d17eb",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v48/0012-irdma-Force-shm-permissions-to-0666.patch",
            sha256="9856ee9aea098842da9ad347d2f9158839389375e770ba7574aa73965651d254",
        )

    with when("@59.0"):
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0001-irdma-Replace-upstream-irdma-provider-with-OOT-v2.5-.patch",
            sha256="4e287d4dfcc9b8e8c2ff58f4f2cdc95ac5b47f3b75fdc4bd25c1d26b10a0db7e",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0002-irdma-Fix-irdma-build-for-rdma-core-v59.patch",
            sha256="0d59303994057614252ac1341862c5856dfcba8943425998b509ff37d969a0df",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0003-irdma-Add-env-param-to-enable-vendor_err-passthro.patch",
            sha256="3a34b5570235e7cb24d2d1b36b06869b06303af938c75315023fea1c11611167",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0004-irdma-Fix-send-queue-leaks-during-CIE-and-flush-comp.patch",
            sha256="65c545626876d21bdb492b9fae349a6c06d5e9ff7816fdbeaf8191cdd34be910",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0005-irdma-Only-set-CQ-shadow-to-odd-values-to-avoid-tran.patch",
            sha256="8f49168a1006513ac409f9489da7973d6594ab6fdc6784bd1026d2b924cc26c4",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0006-irdma-Always-set-CQ-shadow-if-the-CQ-is-empty-upon-p.patch",
            sha256="deb369403c73cda41910737727c81eae0b3546b354cc8ce967e1e8370a785fcb",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0007-irdma-Add-UD-queue-depth-clamping-support.patch",
            sha256="b8d75b7e45257bd6e13b8deb5ae4295bd1a01dab2c77ae19befbb6441d5f8de0",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0008-irdma-Add-env-param-for-overriding-user-CQ-size.patch",
            sha256="3e35969ddeff456bd27cdb08ce86490ddb65e7bf88c10077f7d248336ef7161a",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0009-irdma-Avoid-CQ-sizes-of-exactly-1-page.patch",
            sha256="a1af65bc53a65ebe2824268dad4d903a691539b24fa24822f1292ae53b830fa5",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0010-irdma-Add-support-for-shared-UD-credit-pool.patch",
            sha256="2300aadc0b2c09501888c56f7c97d4884c1b5186c8af3573e2d65d7e1affdc67",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0011-irdma-Change-default-shared-credits-value-to-64.patch",
            sha256="1815de349599850a51707e9f9263c95658971fc00f204e109ad05b5db90d17eb",
        )
        patch(
            f"{_IRDMA_OOT_BASE_URL}/rdma-core-v59/0012-irdma-Force-shm-permissions-to-0666.patch",
            sha256="9856ee9aea098842da9ad347d2f9158839389375e770ba7574aa73965651d254",
        )

    @run_after("install")
    def install_licenses(self):
        license_dir = join_path(self.prefix.share, "licenses", "rdma-core")
        mkdirp(license_dir)
        for name in ("COPYING.BSD_FB", "COPYING.BSD_MIT", "COPYING.GPL2", "COPYING.md"):
            src = join_path(self.stage.source_path, name)
            if os.path.exists(src):
                install(src, license_dir)
