/*
	Copyright (C) 2015 Apple Inc. All Rights Reserved.
	See LICENSE.txt for this sample’s licensing information
	
	Abstract:
	View controller for the F16 audio unit. This is the app extension's principal class, responsible for creating both the audio unit and its view.
*/

import UIKit
import CoreAudioKit

open class F16ViewController: AUViewController, AUAudioUnitFactory, UIPopoverPresentationControllerDelegate, FilterViewDelegate, MenuTableViewControllerDelegate {
    // MARK: Properties
    @IBOutlet weak var f16Logo: UIImageView!
    @IBOutlet weak var blamsoftLogo: UIImageView!
   
    @IBOutlet weak var modeBox: DropdownBox!
    @IBOutlet weak var saturationSlider: LinearSlider!
    @IBOutlet weak var frequencySlider: BWCircularSlider!
    @IBOutlet weak var resonanceSlider: LinearSlider!
    @IBOutlet weak var mixSlider: BWCircularSlider!

    @IBOutlet weak var bodeView: FilterView!
    
    @IBAction func modeChange(_ sender: DropdownBox) {
        let builtInPlugInsURL = Bundle.main.builtInPlugInsURL!
        let pluginURL = builtInPlugInsURL.appendingPathComponent("F16AppExtension.appex")
        let appExtensionBundle = Bundle(url: pluginURL)
        let storyboard = UIStoryboard(name: "ModeMenu", bundle: appExtensionBundle)
        let menuViewController: MenuTableViewController = storyboard.instantiateViewController(withIdentifier: "MenuViewController") as! MenuTableViewController
        menuViewController.delegate = self
        menuViewController.section = "mode"
        menuViewController.modalPresentationStyle = .popover
        //let tableView: UITableView = menuViewController.view as! UITableView
        //let rect: CGRect = tableView.rectForSection(tableView.numberOfSections-1)
        let width: CGFloat = 150.0
        let height: CGFloat = 0.8*view.frame.size.height
        menuViewController.preferredContentSize = CGSize(width: width, height: height)
        
        let popoverMenuViewController = menuViewController.popoverPresentationController
        popoverMenuViewController?.permittedArrowDirections = .any
        popoverMenuViewController?.delegate = self
        popoverMenuViewController?.sourceView = view
        popoverMenuViewController?.sourceRect = CGRect(
            x: sender.frame.origin.x + sender.frame.size.width/2,
            y: sender.frame.origin.y + sender.frame.size.height/2,
            width: 1,
            height: 1)
        
        present(
            menuViewController,
            animated: true,
            completion: nil)
    }
    
    func didTapMenu(_ section: String, name: String, row: Int) {
        print("\(section) \(name), \(row)");
        dismiss(animated: true, completion: nil)
        
        if (section == "mode") {
            modeParameter?.setValue(modeParameter!.value, originator: parameterObserverToken!, atHostTime: 0, eventType: .touch)
            modeParameter?.setValue(Float(row), originator: parameterObserverToken!, atHostTime: 0, eventType: .value)
            modeParameter?.setValue(Float(row), originator: nil, atHostTime: 0, eventType: .release)
            self.bodeView.mode = Int(modeParameter!.value)
            modeBox.displayText = name
            modeBox.setNeedsDisplay()
        }
    }

    // Frequency Slider
    @IBAction func frequencySliderChanged(_ sender: BWCircularSlider) {
        frequencyParameter?.setValue(2*pow(10, 1 + 3*sender.knobValue), originator: parameterObserverToken!, atHostTime: 0, eventType: .touch)
        self.bodeView.frequency = frequencyParameter!.value
        sender.displayText = String(format: "%.0f", frequencyParameter!.value)
    }
    
    @IBAction func frequencySliderDidBegin(_ sender: BWCircularSlider) {
        frequencyParameter?.setValue(2*pow(10, 1 + 3*sender.knobValue), originator: parameterObserverToken!, atHostTime: 0, eventType: .value)
    }
    
    @IBAction func frequencySliderDidEnd(_ sender: BWCircularSlider) {
        frequencyParameter?.setValue(2*pow(10, 1 + 3*sender.knobValue), originator: nil, atHostTime: 0, eventType: .release)
        self.bodeView.frequency = frequencyParameter!.value
        sender.displayText = String(format: "%.0f", frequencyParameter!.value)
    }
    
    // Resonance Slider
    @IBAction func resonanceSliderChanged(_ sender: LinearSlider) {
        resonanceParameter?.setValue(10*sender.knobValue, originator: parameterObserverToken!, atHostTime: 0, eventType: .touch)
        self.bodeView.resonance = resonanceParameter!.value
        sender.displayText = String(format: "%.1f", resonanceParameter!.value)
    }
    
    @IBAction func resonanceSliderDidBegin(_ sender: LinearSlider) {
        resonanceParameter?.setValue(10*sender.knobValue, originator: parameterObserverToken!, atHostTime: 0, eventType: .value)
    }
    
    @IBAction func resonanceSliderDidEnd(_ sender: LinearSlider) {
        resonanceParameter?.setValue(10*sender.knobValue, originator: nil, atHostTime: 0, eventType: .release)
        self.bodeView.resonance = resonanceParameter!.value
        sender.displayText = String(format: "%.1f", resonanceParameter!.value)
    }
    
    // Mix Slider
    @IBAction func mixSliderChanged(_ sender: BWCircularSlider) {
        mixParameter?.setValue(100*sender.knobValue, originator: parameterObserverToken!, atHostTime: 0, eventType: .touch)
        sender.displayText = String(format: "%.0f", mixParameter!.value)
    }
    
    @IBAction func mixSliderDidBegin(_ sender: BWCircularSlider) {
        mixParameter?.setValue(100*sender.knobValue, originator: parameterObserverToken!, atHostTime: 0, eventType: .value)
    }
    
    @IBAction func mixSliderDidEnd(_ sender: BWCircularSlider) {
        mixParameter?.setValue(100*sender.knobValue, originator: nil, atHostTime: 0, eventType: .release)
        sender.displayText = String(format: "%.0f", mixParameter!.value)
    }
    
    // Saturation Slider
    @IBAction func saturationSliderChanged(_ sender: LinearSlider) {
        saturationParameter?.setValue(10*sender.knobValue, originator: parameterObserverToken!, atHostTime: 0, eventType: .touch)
        sender.displayText = String(format: "%.1f", saturationParameter!.value)
    }
    
    @IBAction func saturationSliderDidBegin(_ sender: LinearSlider) {
        saturationParameter?.setValue(10*sender.knobValue, originator: parameterObserverToken!, atHostTime: 0, eventType: .value)
    }
    
    @IBAction func saturationSliderDidEnd(_ sender: LinearSlider) {
        saturationParameter?.setValue(10*sender.knobValue, originator: nil, atHostTime: 0, eventType: .release)
        sender.displayText = String(format: "%.1f", saturationParameter!.value)
    }
    
    // Layout
    override open func viewWillLayoutSubviews() {
        // F16 Logo Layout
        f16Logo.frame.size.height = 0.1*view.frame.height
        f16Logo.frame.size.width = 1347*f16Logo.frame.size.height/172
        f16Logo.frame.origin.x = view.frame.width/2 - f16Logo.frame.size.width/2
        f16Logo.frame.origin.y = 0.25*f16Logo.frame.size.height
        
        // Blamsoft Logo Layout
        let blamsoftAspectRatio = blamsoftLogo.frame.size.width/blamsoftLogo.frame.size.height
        blamsoftLogo.frame.size.height = 0.07*view.frame.height
        blamsoftLogo.frame.size.width = blamsoftLogo.frame.size.height*blamsoftAspectRatio
        blamsoftLogo.frame.origin.x = view.frame.width/2  - blamsoftLogo.frame.size.width/2
        blamsoftLogo.frame.origin.y = view.frame.size.height - blamsoftLogo.frame.size.height - 0.4*blamsoftLogo.frame.size.height
        
        // Mode Layout
        modeBox.frame.size.width = 1.5*view.frame.width/8
        modeBox.frame.size.height = modeBox.frame.size.width/(3*1.5)
        modeBox.frame.origin.x = view.frame.width/2 + f16Logo.frame.size.width/2 + 0.011*view.frame.size.width
        modeBox.frame.origin.y = view.frame.size.height/12 - modeBox.frame.size.height/2

        // Mix Layout
        mixSlider.frame.size.width = view.frame.width/8
        mixSlider.frame.size.height = 1.6*mixSlider.frame.size.width
        mixSlider.frame.origin.x = 1.1*view.frame.width/12 - mixSlider.frame.size.width/2
        mixSlider.frame.origin.y = view.frame.size.height/2 - mixSlider.frame.size.height/2 + 0.2*view.frame.size.height

        // Saturation Layout
        saturationSlider.frame.size.width = view.frame.width/8
        saturationSlider.frame.size.height = 1.0*saturationSlider.frame.size.width
        saturationSlider.frame.origin.x = 1.1*view.frame.width/12 - saturationSlider.frame.size.width/2
        saturationSlider.frame.origin.y = view.frame.size.height/4 - saturationSlider.frame.size.height/2
        
        // Frequency Layout
        frequencySlider.frame.size.width = view.frame.width/8
        frequencySlider.frame.size.height = 1.6*frequencySlider.frame.size.width
        frequencySlider.frame.origin.x = 10.9*view.frame.width/12 - frequencySlider.frame.size.width/2
        frequencySlider.frame.origin.y = view.frame.size.height/2 - frequencySlider.frame.size.height/2 + 0.2*view.frame.size.height
        
        // Resonance Layout
        resonanceSlider.frame.size.width = view.frame.width/8
        resonanceSlider.frame.size.height = 1.0*resonanceSlider.frame.size.width
        resonanceSlider.frame.origin.x = 10.9*view.frame.width/12 - resonanceSlider.frame.size.width/2
        resonanceSlider.frame.origin.y = view.frame.size.height/4 - resonanceSlider.frame.size.height/2
        
        // Bode Layout
        bodeView.frame.size.width = 8*view.frame.width/12
        bodeView.frame.size.height = 0.73*view.frame.height
        bodeView.frame.origin.x = 1.9*view.frame.width/12
        bodeView.frame.origin.y = 0.14*view.frame.height
        bodeView.delegate = self
        
        guard audioUnit != nil else { return }
        connectViewWithAU()
    }
    
    /*
		When this view controller is instantiated within the F16App, its
        audio unit is created independently, and passed to the view controller here.
	*/
    open var audioUnit: AUv3F16? {
        didSet {
			/*
				We may be on a dispatch worker queue processing an XPC request at 
                this time, and quite possibly the main queue is busy creating the 
                view. To be thread-safe, dispatch onto the main queue.
				
				It's also possible that we are already on the main queue, so to
                protect against deadlock in that case, dispatch asynchronously.
			*/
			DispatchQueue.main.async {
				if self.isViewLoaded {
					self.connectViewWithAU()
				}
			}
        }
    }
	
    var modeParameter: AUParameter?
    var frequencyParameter: AUParameter?
    var resonanceParameter: AUParameter?
    var saturationParameter: AUParameter?
    var mixParameter: AUParameter?
    
	var parameterObserverToken: AUParameterObserverToken?
    
	/*
		This implements the required `NSExtensionRequestHandling` protocol method.
		Note that this may become unnecessary in the future, if `AUViewController`
        implements the override.
	*/
	open override func beginRequest(with context: NSExtensionContext) { }
	
	/*
		This implements the required `AUAudioUnitFactory` protocol method.
		When this view controller is instantiated in an extension process, it 
        creates its audio unit.
	*/
	open func createAudioUnit(with componentDescription: AudioComponentDescription) throws -> AUAudioUnit {
        audioUnit = try AUv3F16(componentDescription: componentDescription, options: [])

        return audioUnit!
	}

    /*
	public override func viewDidLoad() {
		super.viewDidLoad()
		
        guard audioUnit != nil else { return }

        connectViewWithAU()
	}
    */
    
	/*
		We can't assume anything about whether the view or the AU is created first.
		This gets called when either is being created and the other has already 
        been created.
	*/
    func parameterObserver (_ address: AUParameterAddress, value: AUValue) -> Void {
        DispatchQueue.main.async {
            if address == self.modeParameter!.address {
                let names: [String] = [
                    "1 Pole Low",
                    "2 Pole Low",
                    "3 Pole Low",
                    "4 Pole Low",
                    "1 Pole High",
                    "2 Pole High",
                    "3 Pole High",
                    "4 Pole High",
                    "2 Pole Band",
                    "4 Pole Band",
                    "2 Pole Notch",
                    "3 Pole Phase",
                    "2 High + 1 Low",
                    "3 High + 1 Low",
                    "2 Notch + 1 Low",
                    "3 Phase + 1 Low"
                ]
                let modeNameIndex = Int(value);
                self.modeBox.displayText = names[modeNameIndex]
                self.modeBox.setNeedsDisplay()
                self.bodeView.mode = Int(value)
            }
            else if address == self.mixParameter!.address {
                self.mixSlider.displayText = String(format: "%.0f", value)
                self.mixSlider.knobValue = value/100
                self.mixSlider.setNeedsDisplay()
            }
            else if address == self.saturationParameter!.address {
                self.saturationSlider.displayText = String(format: "%.1f", value)
                self.saturationSlider.knobValue = value/10
                self.saturationSlider.setNeedsDisplay()
            }
            else if address == self.frequencyParameter!.address {
                self.frequencySlider.displayText = String(format: "%.0f", value)
                self.frequencySlider.knobValue = (log10(value/2) - 1)/3
                self.frequencySlider.setNeedsDisplay()
                self.bodeView.frequency = value
            }
            else if address == self.resonanceParameter!.address {
                self.resonanceSlider.displayText = String(format: "%.1f", value)
                self.resonanceSlider.knobValue = value/10
                self.resonanceSlider.setNeedsDisplay()
                self.bodeView.resonance = value
            }
        }
    }
    
    // Filter display change functions
    func filterView(_ filterView: FilterView, changedFrequency value: Float) {
        frequencyParameter?.setValue(value, originator: parameterObserverToken!, atHostTime: 0, eventType: .value)
        parameterObserver(frequencyParameter!.address, value: value)
    }
    
    func filterView(_ filterView: FilterView, changedResonance value: Float) {
        resonanceParameter?.setValue(value, originator: parameterObserverToken!, atHostTime: 0, eventType: .value)
        parameterObserver(resonanceParameter!.address, value: value)
    }
    
    // Filter display begin functions
    func filterView(_ filterView: FilterView, didBeginFrequency _: Float) {
        frequencyParameter?.setValue(frequencyParameter!.value, originator: parameterObserverToken!, atHostTime: 0, eventType: .touch)
    }
    
    func filterView(_ filterView: FilterView, didBeginResonance _: Float) {
        resonanceParameter?.setValue(resonanceParameter!.value, originator: parameterObserverToken!, atHostTime: 0, eventType: .touch)
    }
    
    // Filter display end functions
    func filterView(_ filterView: FilterView, didEndFrequency value: Float) {
        frequencyParameter?.setValue(value, originator: parameterObserverToken!, atHostTime: 0, eventType: .release)
        self.frequencySlider.displayText = String(format: "%.0f", value)
        self.frequencySlider.knobValue = (log10(value/2) - 1)/3
        self.frequencySlider.setNeedsDisplay()
    }
    
    func filterView(_ filterView: FilterView, didEndResonance value: Float) {
        resonanceParameter?.setValue(value, originator: parameterObserverToken!, atHostTime: 0, eventType: .release)
        self.resonanceSlider.displayText = String(format: "%.1f", value)
        self.resonanceSlider.knobValue = value/10
        self.resonanceSlider.setNeedsDisplay()
    }
    
	func connectViewWithAU() {
		guard let paramTree = audioUnit?.parameterTree else { return }
        
        if (parameterObserverToken == nil) {
        
            modeParameter = paramTree.value(forKey: "mode") as? AUParameter
            frequencyParameter = paramTree.value(forKey: "frequency") as? AUParameter
            resonanceParameter = paramTree.value(forKey: "resonance") as? AUParameter
            saturationParameter = paramTree.value(forKey: "saturation") as? AUParameter
            mixParameter = paramTree.value(forKey: "mix") as? AUParameter

            parameterObserverToken = paramTree.token(byAddingParameterObserver: parameterObserver)
        }
        
        parameterObserver(modeParameter!.address, value: modeParameter!.value)
        parameterObserver(frequencyParameter!.address, value: frequencyParameter!.value)
        parameterObserver(resonanceParameter!.address, value: resonanceParameter!.value)
        parameterObserver(saturationParameter!.address, value: saturationParameter!.value)
        parameterObserver(mixParameter!.address, value: mixParameter!.value)

	}
}
