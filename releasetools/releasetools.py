#!/bin/env python3
#
# Copyright (C) 2020 The LineageOS Project
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

import common
import os
import re

def FullOTA_InstallBegin(info):
  repart_path = os.path.join(info.info_dict["tool_extensions"], "repartition.sh")
  with open(repart_path, "rb") as f:
    common.ZipWriteStr(info.output_zip, "repartition.sh", f.read())
  info.script.Print("Checking GPT for init_boot and vendor_boot...")
  info.script.AppendExtra('package_extract_file("repartition.sh", "/tmp/repartition.sh");')
  info.script.AppendExtra('set_metadata("/tmp/repartition.sh", "uid", 0, "gid", 0, "mode", 0755);')
  info.script.AppendExtra('ifelse(run_program("/tmp/repartition.sh") == 0, ui_print("GPT ready."), abort("GPT updated ! Reboot to recovery and Flash."));')
  return

def FullOTA_InstallEnd(info):
  OTA_InstallEnd(info)
  return

def IncrementalOTA_InstallEnd(info):
  info.input_zip = info.target_zip
  OTA_InstallEnd(info)
  return

def AddImage(info, dir, basename, dest):
  data = info.input_zip.read(dir + "/" + basename)
  common.ZipWriteStr(info.output_zip, basename, data)
  info.script.Print("Patching {} image unconditionally...".format(dest.split('/')[-1]))
  info.script.AppendExtra('package_extract_file("%s", "%s");' % (basename, dest))

def OTA_InstallEnd(info):
  AddImage(info, "IMAGES", "dtbo.img", "/dev/block/by-name/dtbo")
  AddImage(info, "IMAGES", "vbmeta.img", "/dev/block/by-name/vbmeta")
  AddImage(info, "IMAGES", "init_boot.img", "/dev/block/by-name/init_boot")
  AddImage(info, "IMAGES", "vendor_boot.img", "/dev/block/by-name/vendor_boot")
  return
