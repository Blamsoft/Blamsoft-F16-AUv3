/*
	Copyright (C) 2015 Apple Inc. All Rights Reserved.
	See LICENSE.txt for this sample’s licensing information
	
	Abstract:
	View for the FilterDemo audio unit. This lets the user adjust the filter cutoff frequency and resonance on an X-Y grid.
*/

import UIKit

/* 
    The `FilterViewDelegate` protocol is used to notify a delegate (`FilterDemoViewController`)
    when the user has changed the frequency or resonance by tapping and dragging 
    in the graph.

    `filterViewDataDidChange(_:)` is called when the view size changes and new 
    frequency data is available.
 */
protocol FilterViewDelegate: AnyObject {
    func filterView(_ filterView: FilterView, changedFrequency frequency: Float)
    func filterView(_ filterView: FilterView, changedResonance resonance: Float)
    func filterView(_ filterView: FilterView, didBeginFrequency frequency: Float)
    func filterView(_ filterView: FilterView, didBeginResonance resonance: Float)
    func filterView(_ filterView: FilterView, didEndFrequency frequency: Float)
    func filterView(_ filterView: FilterView, didEndResonance resonance: Float)
}

class FilterView: UIView {
    // MARK: Properties
    
    static let defaultMinHertz: Float = 20.0
    static let defaultMaxHertz: Float = 20000.0

    var touchOrigin: CGPoint = CGPoint(x: 0.0, y: 0.0)
    let logBase = 2
    var leftMargin:   CGFloat = 54.0
    var rightMargin:  CGFloat = 10.0
    var bottomMargin: CGFloat = 40.0
    var labelWidth: CGFloat = 40.0
    var labelHeight: CGFloat = 40.0
    let numDBLines   = 5
    let maximumdB = 48
    let minimumdB = -72
    let gridLineCount = 10
    let maxNumberOfResponseFrequencies = 1024

    var frequencies: [Double]?
    var dbLabels = [CATextLayer]()
    var frequencyLabels = [CATextLayer]()
    var dbLines = [CALayer]()
    var freqLines = [CALayer]()
    var controls = [CALayer]()
    
    var containerLayer = CALayer()
    var graphLayer = CALayer()
    var curveLayer: CAShapeLayer?
    var strokeLayer: CAShapeLayer?
    var gradientLayer: CAGradientLayer?
    
    // The delegate to notify of paramater and size changes.
    weak var delegate: FilterViewDelegate?

    var editPoint = CGPoint.zero
    var touchDown = false
    
    func updateFilterViewFrequencyAndMagnitudes() {
        // Get an array of frequencies from the view.
        let frequencies = frequencyDataForDrawing()
        
        func addrc(_ n1: Double, _ n2: [Double]) -> [Double] {
            let a = n1 + n2[0]
            let b = n2[1]
            return [a, b]
        }
        func add(_ n1: [Double], _ n2: [Double]) -> [Double] {
            let a = n1[0] + n2[0]
            let b = n1[1] + n2[1]
            return [a, b]
        }
        func subrc(_ n1: Double, _ n2: [Double]) -> [Double] {
            let a = n1 - n2[0]
            let b = -n2[1]
            return [a, b]
        }
        func sub(_ n1: [Double], _ n2: [Double]) -> [Double] {
            let a = n1[0] - n2[0]
            let b = n1[1] - n2[1]
            return [a, b]
        }
        func multrc(_ n1: Double, _ n2: [Double]) -> [Double] {
            let a = n1*n2[0]
            let b = n1*n2[1]
            return [a, b]
        }
        func mult(_ n1: [Double], _ n2: [Double]) -> [Double] {
            let a = n1[0]*n2[0] - n1[1]*n2[1]
            let b = n1[0]*n2[1] + n1[1]*n2[0]
            return [a, b]
        }
        func divrc(_ n1: Double, _ n2: [Double]) -> [Double] {
            let a = (n1*n2[0])/(n2[0]*n2[0] + n2[1]*n2[1])
            let b = -n1*n2[1]/(n2[0]*n2[0] + n2[1]*n2[1])
            return [a, b]
        }
        func divcr(_ n1: [Double], _ n2: Double) -> [Double] {
            let a = n1[0]/n2
            let b = n1[1]/n2
            return [a, b]
        }
        func div(_ n1: [Double], _ n2: [Double]) -> [Double] {
            let a = (n1[0]*n2[0] + n1[1]*n2[1])/(n2[0]*n2[0] + n2[1]*n2[1])
            let b = (n1[1]*n2[0] - n1[0]*n2[1])/(n2[0]*n2[0] + n2[1]*n2[1])
            return [a, b]
        }
        func abs(_ n1: [Double]) -> Double {
            return sqrt(n1[0]*n1[0] + n1[1]*n1[1])
        }
        
        let wc = 2*Double.pi*Double(self.frequency)
        let k = 3.8*0.1*Double(self.resonance)
        var comp = 0.0
        let i = [0.0, 1.0]
        
        // Get the corresponding magnitudes from the AU.
        let magnitudes: [Double] = frequencies.map {
            let w = 2*Double.pi*$0
            let s = multrc(w, i)
            let G1 = divrc(1.0, addrc(1.0, divcr(s, wc)))
            let bot = addrc(1.0, multrc(k, mult(G1, mult(G1, mult(G1, G1)))))
            let LP1_top = G1
            let LP2_top = mult(G1, G1)
            let LP3_top = mult(G1, mult(G1, G1))
            let LP4_top = mult(G1, mult(G1, mult(G1, G1)))
            var top: [Double] = [1.0, 0.0]
            if (mode == 0) { // LP1
                top = LP1_top
                comp = 0.25*k
            }
            else if (mode == 1) { // LP2
                top = LP2_top
                comp = 0.25*k
            }
            else if (mode == 2) { //LP3
                top = LP3_top
                comp = 0.25*k
            }
            else if (mode == 3) { //LP4
                top = LP4_top
                comp = 0.25*k
            }
            else if (mode == 4) { //HP1
                top = subrc(1.0 , LP1_top)
            }
            else if (mode == 5) { //HP2
                top = addrc(1.0, add(multrc(-2.0, LP1_top), LP2_top))
            }
            else if (mode == 6) { //HP3
                top = add(subrc(1.0, multrc(3.0, LP1_top)), sub(multrc(3.0, LP2_top), LP3_top))
            }
            else if (mode == 7) { //HP4
                top = add(subrc(1.0, multrc(4.0, LP1_top)), add(sub(multrc(6.0, LP2_top), multrc(4.0, LP3_top)), LP4_top))
            }
            else if (mode == 8) { //BP2
                top = add(multrc(2.0, LP1_top), multrc(-2.0, LP2_top))
            }
            else if (mode == 9) { //BP4
                top = add(multrc(4.0, LP2_top), add(multrc(-8.0, LP3_top), multrc(4.0, LP4_top)))
            }
            else if (mode == 10) { //NO2
                top = add(subrc(1.0, multrc(2.0, LP1_top)), multrc(2.0, LP2_top))
            }
            else if (mode == 11) { //AP3
                top = add(subrc(1.0, multrc(3.0, LP1_top)), sub(multrc(6.0, LP2_top), multrc(4.0, LP3_top)))
            }
            else if (mode == 12) { //HP2_LP1
                top = divcr(add(sub(LP1_top, multrc(2.0, LP2_top)), LP3_top), 0.384900179457943)
            }
            else if (mode == 13) { //HP3_LP1
                top = divcr(add(sub(LP1_top, multrc(3.0, LP2_top)), sub(multrc(3.0, LP3_top), LP4_top)), 0.3247595264189695)
            }
            else if (mode == 14) { //NO2_LP1
                top = add(sub(LP1_top, multrc(2.0, LP2_top)), multrc(2.0, LP3_top))
            }
            else if (mode == 15) { //AP3_LP1
                top = divcr(add(sub(LP1_top, multrc(3.0, LP2_top)), sub(multrc(6.0, LP3_top), multrc(4.0, LP4_top))), 0.880086296522053)
            }
            let g = multrc(1.0 + comp, div(top, bot))
            var db = 20*log10(abs(g))
            if (mode == 10 || mode == 14) && db < Double(minimumdB)  { // Notches
                db = Double(minimumdB)
            }
            else if db > Double(maximumdB) {
                db = Double(maximumdB)
            }
            else if db != db  {
                if (mode == 10 || mode == 14) { // Notches
                    db = Double(minimumdB)
                }
                else {
                    db = Double(maximumdB)
                }
            }
            return db
        }
        
        setMagnitudes(magnitudes)
    }
    
    var resonance: Float = 0.0 {
        willSet {
        }
        
        didSet {
            // Clamp the resonance to min/max values.
            if resonance > 10 {
                resonance = 10
            }
			else if resonance < 0 {
                resonance = 0
            }

            editPoint.y = floor(locationForDBValue(resonance))
            updateFilterViewFrequencyAndMagnitudes()
            
            // Do not notify delegate that the resonance changed; that would create a feedback loop.
        }
    }
    
    var frequency: Float = FilterView.defaultMinHertz {
        willSet {
        }
        
        didSet {
            if frequency > FilterView.defaultMaxHertz {
                frequency = FilterView.defaultMaxHertz
            }
			else if frequency < FilterView.defaultMinHertz {
                frequency = FilterView.defaultMinHertz
            }

            editPoint.x = leftMargin + floor(locationForFrequencyValue(frequency))
            updateFilterViewFrequencyAndMagnitudes()
            
            // Do not notify delegate that the frequency changed; that would create a feedback loop.
        }
    }
    
    var mode: Int = 0 {
        willSet {
        }
        
        didSet {
            updateFilterViewFrequencyAndMagnitudes()
        }
    }
    
    /*
		The frequencies are plotted on a logorithmic scale. This method returns a
		frequency value based on a fractional grid position.
	 */
    func valueAtGridIndex(_ index: Float) -> Float {   
        return FilterView.defaultMinHertz * powf(Float(logBase), index)
    }
    
    func logValueForNumber(_ number: Float, base: Float) -> Float {
        return logf(number) / logf(base)
    }
	
	/*
		Prepares an array of frequencies that the AU needs to supply magnitudes for.
		This array is cached until the view size changes (on device rotation, etc).
	 */   
	func frequencyDataForDrawing() -> [Double] {
        let width = graphLayer.frame.size.width
        
        var pixelRatio = Int(ceil(width / CGFloat(maxNumberOfResponseFrequencies)))
        var locationsCount = maxNumberOfResponseFrequencies
        
        if pixelRatio <= 1 {
            pixelRatio = 1
            locationsCount = Int(width)
        }

        let cutoffLocation = locationForFrequencyValue(frequency)
        var location = CGFloat(fmod(cutoffLocation, CGFloat(pixelRatio)))
        
        frequencies = (0..<locationsCount).map { _ in
            if location > CGFloat(width) {
                return Double(FilterView.defaultMaxHertz)
            }
            else {
                let frequency = frequencyValueForLocation(location)
                
                location += CGFloat(pixelRatio)
                
                return Double(frequency)
            }
        }
        
        return frequencies!
    }
    
	/*
		Generates a bezier path from the frequency response curve data provided by 
		the view controller. Also responsible for keeping the control point in sync.
	 */
    func setMagnitudes(_ magnitudeData: [Double]) {
        // If no curve layer exists, create one using the configuration closure.
        curveLayer = curveLayer ?? {
            let curveLayer = CAShapeLayer()
            curveLayer.bounds = graphLayer.bounds
            curveLayer.frame = CGRect(x: leftMargin, y: bottomMargin, width: graphLayer.frame.size.width, height: graphLayer.frame.height)
            
            curveLayer.lineWidth = 0
            curveLayer.fillColor = UIColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 1.0).cgColor
            
            //graphLayer.addSublayer(curveLayer)
            
            return curveLayer
        }()
        
        strokeLayer = strokeLayer ?? {
            let strokeLayer = CAShapeLayer()
            strokeLayer.bounds = graphLayer.bounds
            strokeLayer.frame = CGRect(x: leftMargin, y: bottomMargin, width: graphLayer.frame.size.width, height: graphLayer.frame.height)
            
            strokeLayer.strokeColor = UIColor(red: 0x2c/255.0, green: 0x2c/255.0, blue: 0xff/255.0, alpha: 1.0).cgColor
            strokeLayer.lineWidth = strokeLayer.frame.height/75
            strokeLayer.lineCap = CAShapeLayerLineCap.butt
            
            strokeLayer.fillColor = UIColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0).cgColor
            
            strokeLayer.mask = curveLayer
            
            graphLayer.addSublayer(strokeLayer)
            
            return strokeLayer
            }()
        
        gradientLayer = gradientLayer ?? {
            let gradientLayer = CAGradientLayer()
            gradientLayer.bounds = graphLayer.bounds
            gradientLayer.frame = CGRect(x: leftMargin, y: bottomMargin, width: graphLayer.frame.size.width, height: graphLayer.frame.height)
         
            gradientLayer.locations = [0.0, 1.0]
            
            let colorTop: AnyObject = UIColor(red: 0x2c/255.0, green: 0x2c/255.0, blue: 0xff/255.0, alpha: 1.0).cgColor
            let colorBottom: AnyObject = UIColor(red: 0x2c/255.0, green: 0x2c/255.0, blue: 0xff/255.0, alpha: 0.3).cgColor
            let arrayOfColors: [AnyObject] = [colorTop, colorBottom]
            gradientLayer.colors = arrayOfColors
            
            gradientLayer.mask = curveLayer
            
            graphLayer.addSublayer(gradientLayer)
            
            return gradientLayer
        }()

        let bezierPath = CGMutablePath()
        let width = graphLayer.frame.size.width
        
        var location: CGFloat = leftMargin
        var first: Bool = true
        
        let frequencyCount = frequencies?.count ?? 0
        
        var pixelRatio = Int(ceil(width / CGFloat(maxNumberOfResponseFrequencies)))
        
        if pixelRatio <= 1 {
            pixelRatio = 1
        }
        
        let ap_pixel = leftMargin + width*CGFloat((log10(sqrt(3.0)*frequency/2.0) - 1.0)/3.0)
        
        for i in 0 ..< frequencyCount {
            let dbValue = magnitudeData[i]
            var dbPos: CGFloat = 0.0
            
            if (dbValue >= Double(minimumdB) && dbValue <= Double(maximumdB)) {
                dbPos = locationForDBValue(Float(dbValue))
                if (mode == 11 || mode == 15) { // Allpass
                    if (ap_pixel > location && ap_pixel < location + 2.0) {
                        dbPos = graphLayer.frame.height + 0.9*bottomMargin
                    }
                }
                if (first) {
                    bezierPath.move(to: CGPoint(x: location, y: dbPos))
                    first = false
                } else {
                    bezierPath.addLine(to: CGPoint(x: location, y: dbPos))
                }
            }
            location += CGFloat(pixelRatio)
        }
        
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strokeLayer!.path = bezierPath
        CATransaction.commit()
      
        bezierPath.addLine(to: CGPoint(x: location, y: graphLayer.frame.height + bottomMargin))
        bezierPath.addLine(to: CGPoint(x: leftMargin, y: graphLayer.frame.height + bottomMargin))
        
        bezierPath.closeSubpath()
        
        // Turn off implict animation on the curve layer.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        curveLayer!.path = bezierPath
        CATransaction.commit()
        
        updateControls(refreshColor: true)
    }
    
    /*
		Calculates the pixel position on the y axis of the graph corresponding to 
		the dB value.
	 */
    func locationForDBValue(_ value: Float) -> CGFloat {
        let step = graphLayer.frame.height / CGFloat(maximumdB - minimumdB)
        
        let location = (CGFloat(value) - CGFloat(minimumdB)) * step
        
        return graphLayer.frame.height - location + bottomMargin
    }
    
    /*
        Calculates the pixel position on the x axis of the graph corresponding to
		the frequency value.
     */
    func locationForFrequencyValue(_ value: Float) -> CGFloat {
        let pixelIncrement = graphLayer.frame.size.width / CGFloat(gridLineCount)
        
        let number = value / Float(FilterView.defaultMinHertz)
        let location = logValueForNumber(number, base: Float(logBase)) * Float(pixelIncrement)
        
        return CGFloat(location)
    }
    
	/*
		Calculates the dB value corresponding to a position value on the y axis of 
		the graph.
	 */
    func dbValueForLocation(_ location: CGFloat) -> Float {        
        let step = graphLayer.frame.height / CGFloat(maximumdB - minimumdB)
        
        return Float(-(((location - bottomMargin) / step) + CGFloat(minimumdB)))
    }
    
    /*
		Calculates the frequency value corresponding to a position value on the x 
		axis of the graph.
	 */
    func frequencyValueForLocation(_ location: CGFloat) -> Float {
        let pixelIncrement = graphLayer.frame.size.width / CGFloat(gridLineCount)
        
        let index = location / CGFloat(pixelIncrement)
        
        return valueAtGridIndex(Float(index))
    }
    
    /*
		Provides a properly formatted string with an appropriate precision for the 
		input value.
	 */
    func stringForValue(_ value: Float) -> String {
        var temp = value
        
        if value >= 1000 {
            temp = temp / 1000
        }
        
        if floor(temp) == temp {
            return String(format: "%.0f", temp)
        }
		else if temp < 10 {
            return String(format: "%.1f", temp)
        }
        else {
            return String(format: "%.0f", temp)
        }
    }
    
    override func awakeFromNib() {
         // Create all of the CALayers for the graph, lines, and labels.
        let scale = UIScreen.main.scale
        
        containerLayer.name = "container"
        containerLayer.anchorPoint = CGPoint.zero
        containerLayer.frame = CGRect(origin: CGPoint.zero, size: layer.bounds.size)
        containerLayer.bounds = containerLayer.frame
        containerLayer.contentsScale = scale
        layer.addSublayer(containerLayer)
        
        graphLayer.name = "graph background"
        graphLayer.borderColor = UIColor.darkGray.cgColor
        graphLayer.borderWidth = 1.0
        graphLayer.backgroundColor = UIColor(white: 0.0, alpha: 1.0).cgColor
        graphLayer.bounds = CGRect(x: 0, y: 0, width: layer.frame.size.width - leftMargin, height: layer.frame.height - bottomMargin)
        graphLayer.frame.size.width = layer.frame.size.width - leftMargin - rightMargin
        graphLayer.frame.size.height = layer.frame.height - bottomMargin
        graphLayer.position = CGPoint(x: leftMargin, y: 0)
        graphLayer.anchorPoint = CGPoint.zero
        graphLayer.contentsScale = scale
        
        containerLayer.addSublayer(graphLayer)

        layer.contentsScale = scale
		
        createDBLabelsAndLines()
        createFrequencyLabelsAndLines()
        createControlPoint()
    }
    
    /*
		Creates the decibel label layers for the vertical axis of the graph and adds 
		them as sublayers of the graph layer. Also creates the db Lines.
	 */
    func createDBLabelsAndLines() {
        var value: Int
        let scale = layer.contentsScale
        
        for index in 0 ... numDBLines {
            value = index * ((maximumdB - minimumdB) / numDBLines) + minimumdB
            let labelLayer = CATextLayer()
        
            // Create the label layers and set their properties.
            labelLayer.string = "\(value)"
            labelLayer.name = String(index)
            labelLayer.font = UIFont(name: "Avenir", size: layer.frame.size.width/22)
            labelLayer.fontSize = layer.frame.size.width/22
            labelLayer.contentsScale = scale
            labelLayer.foregroundColor = UIColor(white: 1.0, alpha: 0.9).cgColor
            labelLayer.alignmentMode = CATextLayerAlignmentMode.right
            
            dbLabels.append(labelLayer)
            containerLayer.addSublayer(labelLayer)
            
            // Create the line labels.
            let lineLayer = CALayer()

            if index == 0 {
                lineLayer.backgroundColor = UIColor(white: 0.65, alpha: 1.0).cgColor
            }
            else {
                lineLayer.backgroundColor = UIColor(white: 0.8, alpha: 1.0).cgColor
            }
            
            dbLines.append(lineLayer)
            
            graphLayer.addSublayer(lineLayer)
        }
    }
    
	/*
		Creates the frequency label layers for the horizontal axis of the graph and
		adds them as sublayers of the graph layer. Also creates the frequency line
        layers.
	 */
    func createFrequencyLabelsAndLines() {
        var value: Float
        
        let scale = layer.contentsScale
        
        for index in 0 ... gridLineCount {
            value = valueAtGridIndex(Float(index))
            
            // Create the label layers and set their properties.
            let labelLayer = CATextLayer()
            labelLayer.font = UIFont(name: "Avenir", size: layer.frame.size.width/22)
            labelLayer.fontSize = layer.frame.size.width/22
            labelLayer.alignmentMode = CATextLayerAlignmentMode.center
            labelLayer.contentsScale = scale
            labelLayer.foregroundColor = UIColor(white: 1.0, alpha: 0.9).cgColor
            labelLayer.anchorPoint = CGPoint.zero
            
            frequencyLabels.append(labelLayer)
            
            // Create the line layers.
            let lineLayer: CALayer = CALayer()
            lineLayer.backgroundColor = UIColor(white: 0.8, alpha: 1.0).cgColor
            freqLines.append(lineLayer)
            graphLayer.addSublayer(lineLayer)
                
            var s = stringForValue(value)

            if value >= 1000 {
                s += "K"
            }
            
            labelLayer.string = s
            
            containerLayer.addSublayer(labelLayer)
        }
    }
    
	/*
		Creates the control point layers comprising of a horizontal and vertical 
		line (crosshairs) and a circle at the intersection.
	 */
    func createControlPoint() {
        var lineLayer = CALayer()
        let controlColor = touchDown ? tintColor.cgColor: UIColor.darkGray.cgColor
        
        lineLayer.backgroundColor = controlColor
        lineLayer.name = "x"
        controls.append(lineLayer)
        //graphLayer.addSublayer(lineLayer)
        
        lineLayer = CALayer()
        lineLayer.backgroundColor = controlColor
        lineLayer.name = "y"
        controls.append(lineLayer)
        //graphLayer.addSublayer(lineLayer)
        
        let circleLayer = CALayer()
        circleLayer.borderColor = controlColor
        circleLayer.borderWidth = 2.0
        circleLayer.cornerRadius = 3.0
        circleLayer.name = "point"
        controls.append(circleLayer)
        
        //graphLayer.addSublayer(circleLayer)
    }
    
    /*
        Updates the position of the control layers and the color if the refreshColor 
        parameter is true. The controls are drawn in a blue color if the user's finger
        is touching the graph and still down.
     */
    func updateControls (refreshColor: Bool) {
        let color = touchDown ? tintColor.cgColor: UIColor.darkGray.cgColor
        
        // Turn off implicit animations for the control layers to avoid any control lag.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        
        for layer in controls {
            switch layer.name! {
                case "point":
                    layer.frame = CGRect(x: editPoint.x - 3, y: editPoint.y-3, width: 7, height: 7).integral
                    layer.position = editPoint
                    
                    if refreshColor {
                        layer.borderColor = color
                    }
                
                case "x":
                    layer.frame = CGRect(x: leftMargin, y: floor(editPoint.y + 0.5), width: graphLayer.frame.size.width, height: 1.0)
                    
                    if refreshColor {
                        layer.backgroundColor = color
                    }
                
                case "y":
                    layer.frame = CGRect(x: floor(editPoint.x) + 0.5, y: bottomMargin, width: 1.0, height: graphLayer.frame.height)
                    
                    if refreshColor {
                        layer.backgroundColor = color
                    }
                
                default:
                    layer.frame = CGRect.zero
            }
        }
        
        CATransaction.commit()
    }
    
    func updateDBLayers() {
 		// Update the positions of the dBLine and label layers.

       for index in 0 ... numDBLines {
            let location = floor(locationForDBValue(Float(index * ((maximumdB - minimumdB) / numDBLines) + minimumdB)))
            
            dbLines[index].frame = CGRect(x: leftMargin, y: location, width: graphLayer.frame.size.width, height: 1.0)
            
            dbLabels[index].frame = CGRect(x: -4, y: location - bottomMargin - labelHeight/2, width: labelWidth, height: labelHeight)
            dbLabels[index].fontSize = layer.frame.size.width/32
        }
    }
    
    func updateFrequencyLayers() {
    	// Update the positions of the frequency line and label layers.

        for index in 0 ... gridLineCount {
            let value = valueAtGridIndex(Float(index))
            let location = leftMargin + floor(locationForFrequencyValue(value))
            
            if index > 0 && index < gridLineCount {
                freqLines[index  - 1].frame = CGRect(x: location, y: bottomMargin, width: 1.0, height: graphLayer.frame.height)
                
                frequencyLabels[index].frame = CGRect(x: location - labelWidth / 2.0, y: graphLayer.frame.height + 4, width: labelWidth, height: labelHeight)
            }
            else {
                frequencyLabels[index].frame = CGRect(x: location - labelWidth / 2.0, y: graphLayer.frame.height + 4, width: labelWidth, height: labelHeight)
            }
            frequencyLabels[index].fontSize = layer.frame.size.width/32
        }
    }
    
	/*
		This function positions all of the layers of the view starting with 
		the horizontal dbLines and lables on the y axis. Next, it positions 
		the vertical frequency lines and labels on the x axis. Finally, it
		positions the controls and the curve layer.

		This method is also called when the orientation of the device changes
		and the view needs to re-layout for the new view size.
	 */
	override func layoutSublayers(of layer: CALayer) {
        if layer === self.layer {
            leftMargin = layer.frame.size.width/12
            rightMargin = layer.frame.size.width/50
            bottomMargin = layer.frame.height/10
            labelWidth = layer.frame.size.width/14
            labelHeight = layer.frame.height/8
            
            // Disable implicit layer animations.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            
            containerLayer.bounds = layer.bounds
            containerLayer.frame = CGRect(origin: CGPoint.zero, size: layer.bounds.size)
            
            graphLayer.bounds = CGRect(x: leftMargin, y: bottomMargin, width: layer.frame.size.width - leftMargin - rightMargin, height: layer.bounds.height - bottomMargin)
            
            graphLayer.frame.size.width = layer.frame.size.width - leftMargin - rightMargin
            graphLayer.frame.size.height = layer.frame.height - bottomMargin
            graphLayer.position = CGPoint(x: leftMargin, y: 0)
            
            updateDBLayers()
            
            updateFrequencyLayers()
            
            editPoint = CGPoint(x: leftMargin + locationForFrequencyValue(frequency), y: locationForDBValue(resonance))
            
            if curveLayer != nil {
                curveLayer!.bounds = graphLayer.bounds
                curveLayer!.frame = CGRect(x: leftMargin, y: bottomMargin, width: graphLayer.frame.size.width, height: graphLayer.frame.height)
            }
            
            if strokeLayer != nil {
                strokeLayer!.bounds = graphLayer.bounds
                strokeLayer!.frame = CGRect(x: leftMargin, y: bottomMargin, width: graphLayer.frame.size.width, height: graphLayer.frame.height)
                strokeLayer!.lineWidth = strokeLayer!.frame.height/75
            }
            
            if gradientLayer != nil {
                gradientLayer!.bounds = graphLayer.bounds
                gradientLayer!.frame = CGRect(x: leftMargin, y: bottomMargin, width: graphLayer.frame.size.width, height: graphLayer.frame.height)
            }
            
            CATransaction.commit()
        }
        
        updateControls(refreshColor: false)
        
        frequencies = nil
    }

    /* 
        If either the frequency or resonance (or both) change, notify the delegate 
        as appropriate.
    
     */

    func changedFrequenciesAndResonance() {
        delegate?.filterView(self, changedFrequency: frequency)
        delegate?.filterView(self, changedResonance: resonance)
    }

    func didBeginFrequenciesAndResonance() {
        delegate?.filterView(self, didBeginFrequency: frequency)
        delegate?.filterView(self, didBeginResonance: resonance)
    }
    
    func didEndFrequenciesAndResonance() {
        delegate?.filterView(self, didEndFrequency: frequency)
        delegate?.filterView(self, didEndResonance: resonance)
    }
    
    // MARK: Touch Event Handling
    
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchOrigin = (touches.first?.location(in: self))!
        didBeginFrequenciesAndResonance()
        touchDown = true
    }
    
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if (touchDown) {
            let pointOfTouch = touches.first?.location(in: self)
            let diffX = pointOfTouch!.x - touchOrigin.x
            frequency = frequencyValueForLocation(locationForFrequencyValue(frequency) + diffX)
            let diffY = pointOfTouch!.y - touchOrigin.y
            resonance -= Float(20*diffY/graphLayer.frame.size.height)
            changedFrequenciesAndResonance()
            touchOrigin = pointOfTouch!
        }
    }
    
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouch(touches: touches)
    }
    
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouch(touches: touches)
    }
    
    func endTouch(touches: Set<UITouch>) {
        if (touchDown) {
            let pointOfTouch = touches.first?.location(in: self)
            let diffX = pointOfTouch!.x - touchOrigin.x
            frequency = frequencyValueForLocation(locationForFrequencyValue(frequency) + diffX)
            let diffY = pointOfTouch!.y - touchOrigin.y
            resonance -= Float(20*diffY/graphLayer.frame.size.height)
            didEndFrequenciesAndResonance()
            touchOrigin = pointOfTouch!
        }
        touchDown = false
    }
}
