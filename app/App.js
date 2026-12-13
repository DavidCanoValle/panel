// App del iPhone (RASD R46, plan 7.3). Versión 1: el panel web dentro de una app nativa, con sus
// datos guardados en el propio móvil (la cola sin conexión y el último panel), micrófono, cámara y
// ubicación. Sin datos ni tokens en el código: el token se pone en Ajustes del panel, como en la web.
import { useRef, useState } from "react";
import { StyleSheet, View, Text, Pressable, Linking } from "react-native";
import { StatusBar } from "expo-status-bar";
import { WebView } from "react-native-webview";

const PANEL = "https://davidcanovalle.github.io/panel/";

export default function App() {
  const web = useRef(null);
  const [error, setError] = useState(null);
  return (
    <View style={styles.fondo}>
      <StatusBar style="dark" />
      {error ? (
        <View style={styles.error}>
          <Text style={styles.titulo}>Sin conexión con el panel</Text>
          <Text style={styles.texto}>{error}</Text>
          <Pressable style={styles.boton} onPress={() => { setError(null); web.current?.reload(); }}>
            <Text style={styles.botonTexto}>Reintentar</Text>
          </Pressable>
        </View>
      ) : null}
      <WebView
        ref={web}
        style={[styles.fondo, error ? { display: "none" } : null]}
        source={{ uri: PANEL }}
        originWhitelist={["https://*"]}
        javaScriptEnabled
        domStorageEnabled
        cacheEnabled
        cacheMode="LOAD_CACHE_ELSE_NETWORK"
        allowsInlineMediaPlayback
        mediaCapturePermissionGrantType="grantIfSameHostElsePrompt"
        geolocationEnabled
        allowsBackForwardNavigationGestures
        pullToRefreshEnabled
        contentInsetAdjustmentBehavior="automatic"
        onError={(e) => setError(e.nativeEvent.description)}
        onShouldStartLoadWithRequest={(r) => {
          // los enlaces de fuera (Google Maps, WeBeep, reels) se abren en su app o en Safari
          if (r.url.startsWith(PANEL) || r.url.startsWith("about:") || r.url.startsWith("blob:")) return true;
          // solo lo que David toca y solo https o mapas; lo demás (scripts, iframes, data:) se ignora
          if (r.navigationType === "click" && /^(https:|maps:|comgooglemaps:)/i.test(r.url)) Linking.openURL(r.url);
          return false;
        }}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  fondo: { flex: 1, backgroundColor: "#f3effa" },
  error: { flex: 1, alignItems: "center", justifyContent: "center", padding: 24, gap: 12 },
  titulo: { fontSize: 20, fontWeight: "700" },
  texto: { fontSize: 15, color: "#555", textAlign: "center" },
  boton: { backgroundColor: "#3d6bff", paddingHorizontal: 20, paddingVertical: 12, borderRadius: 999 },
  botonTexto: { color: "#fff", fontWeight: "600" },
});
