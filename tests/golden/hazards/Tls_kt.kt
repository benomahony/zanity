package demo

import javax.net.ssl.HostnameVerifier
import javax.net.ssl.X509TrustManager

object TrustEveryone : X509TrustManager {
    override fun checkClientTrusted(chain: Array<java.security.cert.X509Certificate>, type: String) {}
    override fun checkServerTrusted(chain: Array<java.security.cert.X509Certificate>, type: String) {}
    override fun getAcceptedIssuers(): Array<java.security.cert.X509Certificate> = arrayOf()
}

object StrictTrust : X509TrustManager {
    override fun checkClientTrusted(chain: Array<java.security.cert.X509Certificate>, type: String) {}
    override fun checkServerTrusted(chain: Array<java.security.cert.X509Certificate>, type: String) {
        throw java.security.cert.CertificateException("untrusted")
    }
    override fun getAcceptedIssuers(): Array<java.security.cert.X509Certificate> = arrayOf()
}

fun clients() {
    val okhttp = OkHttpClient.Builder().hostnameVerifier { _, _ -> true }.build()
    val verifier = HostnameVerifier { _, _ -> true }
    val noop = NoopHostnameVerifier.INSTANCE
    val strategy = TrustAllStrategy()
    val pinned = HostnameVerifier { host, _ -> host == "example.com" }
    val strict = OkHttpClient.Builder().hostnameVerifier { _, _ -> false }.build()
}
