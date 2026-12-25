//
//  ViewController.swift
//  Gesture-Recognition-101-CoreML-ARKit
//
//  Ported from ARKit to AVCapture for A8 devices (iPhone 6 / iOS 12).
//  ML/Vision gesture classification logic unchanged.
//

import UIKit
import AVFoundation
import Vision

class ViewController: UIViewController {

    let dispatchQueueML = DispatchQueue(label: "com.hw.dispatchqueueml") // A Serial Queue
    var visionRequests = [VNRequest]()

    var captureSession: AVCaptureSession!
    var previewLayer: AVCaptureVideoPreviewLayer!
    var latestBuffer: CVPixelBuffer?

    let debugTextView: UITextView = {
        let t = UITextView(frame: CGRect(x: 0, y: 20, width: UIScreen.main.bounds.width, height: 100))
        t.isEditable = false
        t.backgroundColor = UIColor(white: 0, alpha: 0.6)
        t.textColor = UIColor.green
        t.font = UIFont(name: "Courier", size: 12)
        t.text = "TOP 3 PROBABILITIES:"
        return t
    }()

    let textOverlay: UITextField = {
        let t = UITextField(frame: CGRect(x: 0, y: UIScreen.main.bounds.height / 2 - 40,
                                          width: UIScreen.main.bounds.width, height: 80))
        t.text = "🙈"
        t.textAlignment = .center
        t.font = UIFont.systemFont(ofSize: 96)
        return t
    }()

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .black
        view.addSubview(debugTextView)
        view.addSubview(textOverlay)

        // --- CAMERA (AVCapture instead of ARKit) ---

        captureSession = AVCaptureSession()
        captureSession.sessionPreset = .high

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              captureSession.canAddInput(input) else {
            debugTextView.text = "No camera available."
            return
        }
        captureSession.addInput(input)

        previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        previewLayer.frame = view.bounds
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.insertSublayer(previewLayer, at: 0)

        let videoOutput = AVCaptureVideoDataOutput()
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: DispatchQueue(label: "camera-frames"))
        if captureSession.canAddOutput(videoOutput) {
            captureSession.addOutput(videoOutput)
        }

        // --- ML & VISION ---

        // Setup Vision Model
        guard let selectedModel = try? VNCoreMLModel(for: example_5s0_hand_model().model) else {
            fatalError("Could not load model. Ensure model has been drag and dropped (copied) to XCode Project.")
        }

        // Set up Vision-CoreML Request
        let classificationRequest = VNCoreMLRequest(model: selectedModel, completionHandler: classificationCompleteHandler)
        classificationRequest.imageCropAndScaleOption = VNImageCropAndScaleOption.centerCrop
        visionRequests = [classificationRequest]

        // Begin Loop to Update CoreML
        loopCoreMLUpdate()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        DispatchQueue.global().async {
            if self.captureSession != nil && !self.captureSession.isRunning {
                self.captureSession.startRunning()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if captureSession != nil && captureSession.isRunning {
            captureSession.stopRunning()
        }
    }

    // MARK: - MACHINE LEARNING

    func loopCoreMLUpdate() {
        // Continuously run CoreML whenever it's ready. (Preventing 'hiccups' in Frame Rate)
        dispatchQueueML.async {
            // 1. Run Update.
                self.updateCoreML()
            // 2. Loop this function.
                self.loopCoreMLUpdate()
        }
    }

    func updateCoreML() {
        // Get latest camera frame (from AVCapture instead of ARFrame)
        let pixbuff: CVPixelBuffer? = latestBuffer
        if pixbuff == nil { return }
        let ciImage = CIImage(cvPixelBuffer: pixbuff!)

        // Prepare CoreML/Vision Request
        let imageRequestHandler = VNImageRequestHandler(ciImage: ciImage, options: [:])

        // Run Vision Image Request
        do {
            try imageRequestHandler.perform(self.visionRequests)
        } catch {
            print(error)
        }
    }

    func classificationCompleteHandler(request: VNRequest, error: Error?) {
        // Catch Errors
        if error != nil {
            print("Error: " + (error?.localizedDescription)!)
            return
        }
        guard let observations = request.results else {
            print("No results")
            return
        }

        // Get Classifications
        let classifications = observations[0...2] // top 3 results
            .flatMap({ $0 as? VNClassificationObservation })
            .map({ "\($0.identifier) \(String(format:" : %.2f", $0.confidence))" })
            .joined(separator: "\n")

        // Render Classifications
        DispatchQueue.main.async {
            // Display Debug Text on screen
            self.debugTextView.text = "TOP 3 PROBABILITIES: \n" + classifications

            // Display Top Symbol
            var symbol = "❎"
            let topPrediction = classifications.components(separatedBy: "\n")[0]
            let topPredictionName = topPrediction.components(separatedBy: ":")[0].trimmingCharacters(in: .whitespaces)
            // Only display a prediction if confidence is above 1%
            let topPredictionScore:Float? = Float(topPrediction.components(separatedBy: ":")[1].trimmingCharacters(in: .whitespaces))
            if (topPredictionScore != nil && topPredictionScore! > 0.01) {
                if (topPredictionName == "fist-UB-RHand") { symbol = "👊" }
                if (topPredictionName == "FIVE-UB-RHand") { symbol = "🖐" }
            }

            self.textOverlay.text = symbol
        }
    }

    // MARK: - HIDE STATUS BAR
    override var prefersStatusBarHidden : Bool { return true }
}

// MARK: - AVCaptureVideoDataOutput Delegate

extension ViewController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if let pb = CMSampleBufferGetImageBuffer(sampleBuffer) {
            latestBuffer = pb
        }
    }
}
