import UIKit

// The app that carries the UI tests, in place of the one Xcode makes (`MarqueeUITests-Runner`): Xcode's template is not
// part of what a Linux machine has.

final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        window?.rootViewController = UIViewController()
        window?.makeKeyAndVisible()
    }
}

final class Delegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = Scene.self
        return configuration
    }
}

// Finds the test bundle through the environment and runs it once the app is up. Xcode's runner loads it by itself too;
// without it the runner starts and waits forever.
guard dlopen("libXCTestBundleInject.dylib", RTLD_NOW) != nil else { fatalError(String(cString: dlerror())) }
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(Delegate.self))
