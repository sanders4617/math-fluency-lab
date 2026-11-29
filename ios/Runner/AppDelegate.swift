import Flutter
import StoreKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let fullAccessID = "com.mathfluencylab.mathFluencyLab.fullaccess"
  private var commerceChannel: FlutterMethodChannel?
  private var transactionUpdates: Task<Void, Never>?
  private var storeActionInProgress = false

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
      GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
      let channel = FlutterMethodChannel(
        name: "com.mathfluencylab/storekit",
        binaryMessenger: engineBridge.applicationRegistrar.messenger()
      )
      transactionUpdates?.cancel()
      commerceChannel = channel
      channel.setMethodCallHandler { [weak self] call, result in
        Task { @MainActor in
          guard let self = self else {
            result(FlutterError(code: "store_unavailable", message: nil, details: nil))
            return
          }
          await self.handleStoreCall(call, result: result)
        }
      }
      transactionUpdates = Task { @MainActor [weak self] in
        for await update in StoreKit.Transaction.updates {
          guard let self = self else { return }
          switch update {
          case .verified(let transaction) where transaction.productID == self.fullAccessID:
            self.commerceChannel?.invokeMethod("entitlementChanged", arguments: await self.access())
            await transaction.finish()
          case .unverified(let transaction, _) where transaction.productID == self.fullAccessID:
            self.commerceChannel?.invokeMethod("entitlementChanged", arguments: "unconfirmed")
          default:
            break
          }
        }
      }
  }

  @MainActor
  private func access() async -> String {
    var unconfirmed = false
    for await item in StoreKit.Transaction.currentEntitlements {
      switch item {
      case .verified(let transaction)
        where transaction.productID == fullAccessID &&
          transaction.productType == .nonConsumable && transaction.revocationDate == nil:
        return "full"
      case .unverified(let transaction, _) where transaction.productID == fullAccessID:
        unconfirmed = true
      default:
        break
      }
    }
    return unconfirmed ? "unconfirmed" : "free"
  }

  @MainActor
  private func product() async throws -> Product? {
    try await Product.products(for: [fullAccessID]).first {
      $0.id == fullAccessID && $0.type == .nonConsumable
    }
  }

  @MainActor
  private func handleStoreCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) async {
    switch call.method {
    case "access":
      result(await access())
    case "price":
      do {
        let item = try await product()
        result(item?.displayPrice)
      } catch {
        result(FlutterError(code: "store_unavailable", message: nil, details: nil))
      }
    case "buy", "restore":
      guard !storeActionInProgress else {
        result(FlutterError(code: "store_busy", message: nil, details: nil))
        return
      }
      storeActionInProgress = true
      defer { storeActionInProgress = false }
      do {
        if call.method == "restore" {
          try await AppStore.sync()
          result(await access())
          return
        }
        guard let product = try await product() else {
          result(FlutterError(code: "store_unavailable", message: nil, details: nil))
          return
        }
        switch try await product.purchase() {
        case .success(let verification):
          if case .verified(let transaction) = verification,
             transaction.productID == fullAccessID,
             transaction.productType == .nonConsumable,
             transaction.revocationDate == nil {
            commerceChannel?.invokeMethod("entitlementChanged", arguments: "full")
            result("full")
            await transaction.finish()
          } else {
            result("unconfirmed")
          }
        case .pending:
          result("pending")
        case .userCancelled:
          result("canceled")
        @unknown default:
          result("unconfirmed")
        }
      } catch StoreKitError.userCancelled {
        result("canceled")
      } catch {
        result(FlutterError(code: "store_failed", message: nil, details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
