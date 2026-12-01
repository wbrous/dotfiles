package main

import (
	"fmt"
	"net/url"
	"os"
	"os/exec"
	"regexp"
	"strings"
)

// ppdText is a minimal PPD: PDF in (passed through unchanged), duplex and mono/colour choices.
const ppdText = `*PPD-Adobe: "4.3"
*FormatVersion: "4.3"
*FileVersion: "1.0"
*LanguageVersion: English
*LanguageEncoding: ISOLatin1
*PCFileName: "mobility.ppd"
*Manufacturer: "PaperCut"
*Product: "(Mobility Print)"
*ModelName: "Mobility Print Cloud"
*ShortNickName: "Mobility Print Cloud"
*NickName: "PaperCut Mobility Print Cloud"
*PSVersion: "(3010.000) 0"
*cupsVersion: 2.4
*cupsModelNumber: 0
*cupsFilter2: "application/vnd.cups-pdf application/pdf 0 -"
*ColorDevice: True
*DefaultColorSpace: RGB
*FileSystem: False
*Throughput: "1"
*LandscapeOrientation: Plus90
*TTRasterizer: Type42

*OpenUI *PageSize/Media Size: PickOne
*OrderDependency: 10 AnySetup *PageSize
*DefaultPageSize: Letter
*PageSize Letter/US Letter: "<</PageSize[612 792]>>setpagedevice"
*PageSize A4/A4: "<</PageSize[595 842]>>setpagedevice"
*PageSize Legal/US Legal: "<</PageSize[612 1008]>>setpagedevice"
*PageSize Tabloid/Tabloid: "<</PageSize[792 1224]>>setpagedevice"
*PageSize A3/A3: "<</PageSize[842 1191]>>setpagedevice"
*CloseUI: *PageSize

*OpenUI *PageRegion/Media Size: PickOne
*OrderDependency: 10 AnySetup *PageRegion
*DefaultPageRegion: Letter
*PageRegion Letter/US Letter: "<</PageSize[612 792]>>setpagedevice"
*PageRegion A4/A4: "<</PageSize[595 842]>>setpagedevice"
*PageRegion Legal/US Legal: "<</PageSize[612 1008]>>setpagedevice"
*PageRegion Tabloid/Tabloid: "<</PageSize[792 1224]>>setpagedevice"
*PageRegion A3/A3: "<</PageSize[842 1191]>>setpagedevice"
*CloseUI: *PageRegion

*DefaultImageableArea: Letter
*ImageableArea Letter/US Letter: "0 0 612 792"
*ImageableArea A4/A4: "0 0 595 842"
*ImageableArea Legal/US Legal: "0 0 612 1008"
*ImageableArea Tabloid/Tabloid: "0 0 792 1224"
*ImageableArea A3/A3: "0 0 842 1191"
*DefaultPaperDimension: Letter
*PaperDimension Letter/US Letter: "612 792"
*PaperDimension A4/A4: "595 842"
*PaperDimension Legal/US Legal: "612 1008"
*PaperDimension Tabloid/Tabloid: "792 1224"
*PaperDimension A3/A3: "842 1191"

*OpenUI *Duplex/2-Sided Printing: PickOne
*OrderDependency: 10 AnySetup *Duplex
*DefaultDuplex: None
*Duplex None/Off: "<</Duplex false>>setpagedevice"
*Duplex DuplexNoTumble/Long Edge: "<</Duplex true/Tumble false>>setpagedevice"
*Duplex DuplexTumble/Short Edge: "<</Duplex true/Tumble true>>setpagedevice"
*CloseUI: *Duplex

*OpenUI *ColorModel/Color Mode: PickOne
*OrderDependency: 10 AnySetup *ColorModel
*DefaultColorModel: RGB
*ColorModel RGB/Color: "<</ProcessColorModel /DeviceRGB>>setpagedevice"
*ColorModel Gray/Grayscale: "<</ProcessColorModel /DeviceGray>>setpagedevice"
*CloseUI: *ColorModel

*DefaultFont: Courier
*Font Courier: Standard "(002.004S)" Standard ROM
`

func cmdPPD(_ []string) error { _, err := fmt.Print(ppdText); return err }

var queueNameUnsafe = regexp.MustCompile(`[^A-Za-z0-9_-]+`)

// queueName turns a server printer name into a valid CUPS queue name ("Winn 208" -> "MP_Winn_208").
func queueName(printer string) string {
	return "MP_" + strings.Trim(queueNameUnsafe.ReplaceAllString(printer, "_"), "_")
}

// cmdQueues (root) creates one CUPS queue per printer, using the system config's token.
// Precondition: backend symlink and PPD already installed by install.sh.
func cmdQueues(_ []string) error {
	if os.Geteuid() != 0 {
		return fmt.Errorf("must run as root")
	}
	cfg, err := loadConfig()
	if err != nil {
		return err
	}
	c, pt, err := openSession(cfg)
	if err != nil {
		return err
	}
	ps, _, err := c.Printers(pt)
	c.Close()
	if err != nil {
		return err
	}
	for _, p := range ps {
		q := queueName(p.Name)
		out, err := exec.Command("lpadmin", "-p", q, "-E",
			"-v", "mobilityprint:///"+url.PathEscape(p.Name),
			"-P", "/usr/share/cups/model/mobilityprint.ppd",
			"-D", p.Name, "-L", p.Description,
			"-o", "printer-error-policy=abort-job").CombinedOutput()
		if err != nil {
			return fmt.Errorf("lpadmin %s: %v: %s", q, err, out)
		}
		fmt.Println("created", q)
	}
	return nil
}
