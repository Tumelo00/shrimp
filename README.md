# 🦐 Shrimp

Mac’te Claude, ChatGPT ve Gemini sohbetlerini yönetmek ve birden fazla ajana sırayla görev vermek için SwiftUI uygulaması. Bu dalın ana uygulaması [MacApp/Shrimp](MacApp/Shrimp). Windows hizmeti ve Tailscale gerekmez.

## Kurulum

macOS 14 veya üzeri ve güncel Xcode ile depo kökünden çalıştırın.

```sh
cd MacApp/Shrimp
swift test
bash build_app.sh
open dist/Shrimp.app
```

Uygulama yerel olarak imzalanır. Betik var olan bir Shrimp.app paketinin üzerine yazmaz. İlk parametreyle farklı bir çıkış klasörü verebilirsiniz. Önceki [Windows istemcisi](MacApp/ClaudeRemote) ve [hizmeti](agent) depoda duruyor. Eski sürümün yükleyicisi bu uygulamayı kurmaz.

## Hesaplar

**Hesaplar** bölümünde her platformun grup ve tekli sohbet bağlantısı seçilir. Web hesabı ve yerel istemci oturumu birbirinden bağımsızdır. Yerleşik web tarayıcısı yoktur.

| Platform | Abonelik | Alternatif |
| --- | --- | --- |
| Claude | Yerel Claude Code ile tarayıcıda giriş | Anthropic API veya elle aktarım |
| ChatGPT | Yerel Codex ile tarayıcıda giriş | OpenAI API veya elle aktarım |
| Gemini | Web hesabına tarayıcıdan erişim | Gemini API veya elle aktarım |

- Abonelikte güncel [Claude Code](https://code.claude.com/docs/en/authentication) veya [Codex](https://developers.openai.com/codex/auth) kurulu olmalı. Uygulama standart kurulum yollarını ve masaüstü uygulamalarındaki bilinen istemci yollarını kontrol eder. Paket içindeki yollar sürüme göre değişebilir. Giriş sayfası açılmazsa Terminal'de ilgili istemcinin `claude auth login --claudeai` veya `codex login` komutunu çalıştırıp **Oturumu kontrol et** seçeneğini kullanın.
- Shrimp yerel istemcileri çalıştırır. Kimlik bilgilerini istemciler yönetir. İstemcinin plan uygunluğu, kullanım sınırları, açık ek kullanım ayarları ve [sağlayıcı koşulları](https://code.claude.com/docs/en/legal-and-compliance) geçerlidir. Tekrar giriş aynı Mac’teki istemcinin hesabını değiştirebilir.
- API isteğe bağlıdır. Model kimliği düzenlenebilir. Anahtarlar macOS Anahtar Zinciri’nde tutulur. Abonelik başarısız olursa uygulama API’ye geçmez.

## Kullanım

1. **Yeni Sohbet** ile tek bir ajan seçin. **Ajan ekle** o konuşmanın kopyasından grup kurar. **Grup Ajan** menüsünden de yeni veya mevcut sohbeti seçebilirsiniz.
2. Platform sayfası Shrimp sohbetlerini ve içe aktarılan geçmişi listeler. Buluttaki geçmiş varsayılan tarayıcıda açılır. Oturum açmak tüm web sohbetlerini eşitlemez. [ChatGPT](https://help.openai.com/en/articles/7260999-exporting-your-chatgpt-history-and-data) veya [Claude](https://support.claude.com/en/articles/9450526-export-your-claude-data) veri arşivini açın. **Sohbet Arşivi** üzerinden conversations JSON dosyalarını seçin (dosya başına en fazla 150 MB). Tek bir konuşma için **Gruba aktar** alanına istediğiniz metni yapıştırabilirsiniz. İçe aktarma metin tabanlıdır. ChatGPT’de etkin dal alınır. Ekler ve orijinal web sohbetindeki sonraki değişiklikler taşınmaz.
3. En az iki farklı ajanı, rollerini, sıralarını ve 1–5 turu seçin. Üyeler sırayla yanıt verir. Her istekte görev, roller ve en son yaklaşık 48.000 karakter o sıradaki sağlayıcıya iletilir. Paylaşmadan önce özel bilgileri çıkarın. Görev yalnızca mesaj gönderildiğinde başlar. Ajanların görevi metin üretmektir. Kod çalıştırma ve otomatik proje düzenleme bu akışta yer almaz.
4. **Durdur** kalan sırayı korur. **Devam et** bekleyen ajandan sürdürür. Elle aktarımda görevi kopyalayın, web sohbetine gönderin ve yanıtı geri yapıştırın. Sağlayıcıya ulaşmış bir isteğin kullanımı iptal sonrasında da sayılabilir.
5. **Dosya Gezgini** içinden İndirilenler’i açın, dosyayı sürükleyin veya Finder’da Shrimp ile açın. Önizleme biçimleri sistemdeki Quick Look desteğine bağlıdır. Bu dosyalar ajanlara otomatik gönderilmez.

Yerel konuşmalar, arşiv, sabitlenen sohbetlerin kimlikleri ve dosya yolları kullanıcının Application Support klasöründe JSON olarak saklanır. Ek uygulama şifrelemesi yoktur. Sağ tıklayarak yerel kaydı kaldırabilirsiniz. Diskteki özgün dosya, web sohbeti ve başka gruplara alınmış kopyalar silinmez.

