# Quadro RTX 4000 on apollo (read 2026-10-30: `lspci -nns 04:00.0`, `lspci -s 04:00.0 -nnv`,
# /sys/bus/pci/devices/0000:04:00.0/iommu_group). Path without function = all four functions
# (VGA, audio, USB, UCSI) of the card, which share IOMMU group 30.
resource "proxmox_hardware_mapping_pci" "rtx4000" {
  name             = "rtx4000"
  comment          = "Quadro RTX 4000 for k8s-wk-2"
  mediated_devices = false

  map = [
    {
      node         = "apollo"
      id           = "10de:1eb1"
      path         = "0000:04:00"
      subsystem_id = "103c:12a0"
      iommu_group  = 30
    },
  ]
}
