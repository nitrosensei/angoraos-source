from angora.dosya import disk_iletisi


def test_disk_iletisi():
    assert disk_iletisi("Error mounting /dev/sdb1: GDBus.Error:org.freedesktop.UDisks2.Error.NotAuthorizedDismissed: x") == ""
    assert disk_iletisi("Error unmounting /dev/sdb1: GDBus.Error:org.freedesktop.UDisks2.Error.DeviceBusy: target is busy").startswith("Diskteki")
    assert disk_iletisi("Error mounting: wrong fs type\n") == "Error mounting: wrong fs type"
