return {
	WrapInFunction       = require("fsprotect.steps.WrapInFunction");
	SplitStrings         = require("fsprotect.steps.SplitStrings");
	Vmify                = require("fsprotect.steps.Vmify");
	ConstantArray        = require("fsprotect.steps.ConstantArray");
	ProxifyLocals  			 = require("fsprotect.steps.ProxifyLocals");
	AntiTamper  				 = require("fsprotect.steps.AntiTamper");
	EncryptStrings 			 = require("fsprotect.steps.EncryptStrings");
	NumbersToExpressions = require("fsprotect.steps.NumbersToExpressions");
	AddVararg 					 = require("fsprotect.steps.AddVararg");
	WatermarkCheck		   = require("fsprotect.steps.WatermarkCheck");
}