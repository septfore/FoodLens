import AuthenticationServices
import CryptoKit
import Flutter
import Security
import StoreKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var appleAuthBridge: AppleSignInBridge?
  private var storeKitBridge: StoreKit2BillingBridge?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    // 1. Native Sign in with Apple köprüsü (Supabase Auth id_token akışı)
    let authBridge = AppleSignInBridge()
    self.appleAuthBridge = authBridge
    let authChannel = FlutterMethodChannel(
      name: "com.foodwise/apple_auth",
      binaryMessenger: messenger
    )
    authChannel.setMethodCallHandler { [weak authBridge] call, result in
      guard call.method == "signInWithApple" else {
        result(FlutterMethodNotImplemented)
        return
      }
      authBridge?.startSignIn(result: result)
    }

    // 2. Native StoreKit 2 faturalandırma köprüsü (iOS 15+)
    let billingBridge = StoreKit2BillingBridge()
    self.storeKitBridge = billingBridge
    let billingChannel = FlutterMethodChannel(
      name: "com.foodwise/revenuecat",
      binaryMessenger: messenger
    )
    billingChannel.setMethodCallHandler { [weak billingBridge] call, result in
      guard let billingBridge else {
        result(
          FlutterError(
            code: "BILLING_UNAVAILABLE",
            message: "Mağaza servisi başlatılamadı.",
            details: nil
          )
        )
        return
      }
      billingBridge.handle(call: call, result: result)
    }
  }
}

// MARK: - Native Sign in with Apple (AuthenticationServices + CryptoKit)

private final class AppleSignInBridge: NSObject,
  ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding
{
  private var pendingResult: FlutterResult?
  private var currentRawNonce: String?

  func startSignIn(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      if self.pendingResult != nil {
        result(
          FlutterError(
            code: "IN_PROGRESS",
            message: "Devam eden bir Apple ile Giriş isteği bulunuyor.",
            details: nil
          )
        )
        return
      }

      let rawNonce = Self.randomNonceString()
      self.currentRawNonce = rawNonce
      self.pendingResult = result

      let provider = ASAuthorizationAppleIDProvider()
      let request = provider.createRequest()
      request.requestedScopes = [.email]
      request.nonce = Self.sha256(rawNonce)

      let controller = ASAuthorizationController(authorizationRequests: [request])
      controller.delegate = self
      controller.presentationContextProvider = self
      controller.performRequests()
    }
  }

  func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    if let keyWindow = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) {
      return keyWindow
    }
    if let firstWindow = scenes.flatMap({ $0.windows }).first {
      return firstWindow
    }
    return UIWindow()
  }

  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    guard let callback = pendingResult else { return }
    let nonce = currentRawNonce
    pendingResult = nil
    currentRawNonce = nil

    guard
      let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
      let tokenData = credential.identityToken,
      let identityToken = String(data: tokenData, encoding: .utf8),
      !identityToken.isEmpty
    else {
      callback(
        FlutterError(
          code: "APPLE_TOKEN_MISSING",
          message: "Apple kimlik belirteci alınamadı.",
          details: nil
        )
      )
      return
    }

    var payload: [String: Any] = ["identityToken": identityToken]
    if let nonce {
      payload["rawNonce"] = nonce
    }
    if let email = credential.email, !email.isEmpty {
      payload["email"] = email
    }
    callback(payload)
  }

  func authorizationController(
    controller: ASAuthorizationController,
    didCompleteWithError error: Error
  ) {
    guard let callback = pendingResult else { return }
    pendingResult = nil
    currentRawNonce = nil

    let nsError = error as NSError
    if nsError.code == ASAuthorizationError.canceled.rawValue {
      callback(
        FlutterError(
          code: "CANCELLED",
          message: "Apple ile Giriş iptal edildi.",
          details: nil
        )
      )
      return
    }

    callback(
      FlutterError(
        code: "APPLE_AUTH_FAILED",
        message: error.localizedDescription,
        details: nil
      )
    )
  }

  private static func randomNonceString(length: Int = 32) -> String {
    precondition(length > 0)
    var randomBytes = [UInt8](repeating: 0, count: length)
    let errorCode = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
    if errorCode != errSecSuccess {
      return UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }
    let charset: [Character] = Array(
      "0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._"
    )
    return String(randomBytes.map { byte in charset[Int(byte) % charset.count] })
  }

  private static func sha256(_ input: String) -> String {
    let inputData = Data(input.utf8)
    let hashedData = SHA256.hash(data: inputData)
    return hashedData.compactMap { String(format: "%02x", $0) }.joined()
  }
}

// MARK: - Native StoreKit 2 Billing Bridge (iOS 15+)

private final class StoreKit2BillingBridge {
  private static let productIds = [
    "foodwise_pro_yearly",
    "foodwise_pro_monthly",
  ]
  private var currentAppUserId: String?

  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "logIn":
      if let args = call.arguments as? [String: Any],
         let userId = args["appUserId"] as? String {
        currentAppUserId = userId
      }
      result(nil)

    case "logOut":
      currentAppUserId = nil
      result(nil)

    case "getOfferings":
      Task {
        do {
          let products = try await Product.products(for: Self.productIds)
          let sorted = products.sorted { lhs, rhs in
            let lIdx = Self.productIds.firstIndex(of: lhs.id) ?? 99
            let rIdx = Self.productIds.firstIndex(of: rhs.id) ?? 99
            return lIdx < rIdx
          }
          let mapped: [[String: Any]] = sorted.map { product in
            let isYearly = product.id.contains("yearly")
            var item: [String: Any] = [
              "productId": product.id,
              "title": product.displayName.isEmpty
                ? (isYearly ? "Yıllık FoodLens Pro" : "Aylık FoodLens Pro")
                : product.displayName,
              "priceLabel": isYearly
                ? "\(product.displayPrice) / yıl"
                : "\(product.displayPrice) / ay",
              "periodLabelTr": isYearly
                ? "Yıllık otomatik yenilenen abonelik"
                : "Aylık otomatik yenilenen abonelik",
              "renewalDetailTr": isYearly
                ? "Dönem bitiminden en az 24 saat önce iptal edilmezse her yıl otomatik yenilenir."
                : "Dönem bitiminden en az 24 saat önce iptal edilmezse her ay otomatik yenilenir.",
            ]
            if isYearly {
              item["badgeTr"] = "En Avantajlı"
            }
            return item
          }
          DispatchQueue.main.async { result(mapped) }
        } catch {
          DispatchQueue.main.async { result([]) }
        }
      }

    case "purchaseProduct":
      guard let args = call.arguments as? [String: Any],
            let productId = args["productId"] as? String,
            !productId.isEmpty else {
        result(
          FlutterError(
            code: "INVALID_PRODUCT",
            message: "Geçersiz abonelik ürünü.",
            details: nil
          )
        )
        return
      }
      let appUserId = currentAppUserId
      Task {
        do {
          let products = try await Product.products(for: [productId])
          guard let product = products.first else {
            DispatchQueue.main.async {
              result([
                "purchased": false,
                "cancelled": false,
                "message": "Abonelik ürünü App Store Connect'te bulunamadı.",
              ])
            }
            return
          }
          var options: Set<Product.PurchaseOption> = []
          if let appUserId, let uuid = UUID(uuidString: appUserId) {
            options.insert(.appAccountToken(uuid))
          }
          let purchaseResult = try await product.purchase(options: options)
          switch purchaseResult {
          case .success(let verification):
            switch verification {
            case .verified(let transaction):
              await transaction.finish()
              DispatchQueue.main.async {
                result([
                  "purchased": true,
                  "cancelled": false,
                ])
              }
            case .unverified:
              DispatchQueue.main.async {
                result([
                  "purchased": false,
                  "cancelled": false,
                  "message": "Satın alma makbuzu doğrulanamadı.",
                ])
              }
            }
          case .userCancelled:
            DispatchQueue.main.async {
              result([
                "purchased": false,
                "cancelled": true,
              ])
            }
          case .pending:
            DispatchQueue.main.async {
              result([
                "purchased": false,
                "cancelled": false,
                "message": "Satın alma onayı bekleniyor.",
              ])
            }
          @unknown default:
            DispatchQueue.main.async {
              result([
                "purchased": false,
                "cancelled": false,
                "message": "Satın alma tamamlanamadı.",
              ])
            }
          }
        } catch {
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "PURCHASE_ERROR",
                message: error.localizedDescription,
                details: nil
              )
            )
          }
        }
      }

    case "restorePurchases":
      Task {
        do {
          try await AppStore.sync()
          var hasActivePro = false
          for await entitlement in Transaction.currentEntitlements {
            if case .verified(let tx) = entitlement,
               Self.productIds.contains(tx.productID),
               tx.revocationDate == nil {
              hasActivePro = true
              break
            }
          }
          DispatchQueue.main.async {
            result(["restored": hasActivePro])
          }
        } catch {
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "RESTORE_ERROR",
                message: error.localizedDescription,
                details: nil
              )
            )
          }
        }
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
