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

Sol alttaki **Hesap → Hesaplar** bölümünde her platformun grup ve tekli sohbet bağlantısı seçilir. Web hesabı ve yerel istemci oturumu birbirinden bağımsızdır. Yerleşik web tarayıcısı yoktur.

| Platform | Abonelik | Alternatif |
| --- | --- | --- |
| Claude | Yerel Claude Code ile tarayıcıda giriş | Anthropic API veya elle aktarım |
| ChatGPT | Yerel Codex ile tarayıcıda giriş | OpenAI API veya elle aktarım |
| Gemini | Web hesabına tarayıcıdan erişim | Gemini API veya elle aktarım |

- Abonelikte güncel [Claude Code](https://code.claude.com/docs/en/authentication) veya [Codex](https://developers.openai.com/codex/auth) kurulu olmalı. Uygulama standart kurulum yollarını ve masaüstü uygulamalarındaki bilinen istemci yollarını kontrol eder. Paket içindeki yollar sürüme göre değişebilir. Giriş sayfası açılmazsa Terminal'de ilgili istemcinin `claude auth login --claudeai` veya `codex login` komutunu çalıştırıp **Oturumu kontrol et** seçeneğini kullanın.
- Shrimp yerel istemcileri çalıştırır. Kimlik bilgilerini istemciler yönetir. İstemcinin plan uygunluğu, kullanım sınırları, açık ek kullanım ayarları ve [sağlayıcı koşulları](https://code.claude.com/docs/en/legal-and-compliance) geçerlidir. Tekrar giriş aynı Mac’teki istemcinin hesabını değiştirebilir.
- API isteğe bağlıdır. Model kimliği düzenlenebilir. Anahtarlar macOS Anahtar Zinciri’nde tutulur. Abonelik başarısız olursa uygulama API’ye geçmez.

## Sohbetler ve geçmiş

- **Yeni Sohbet** ile tek bir ajanla başlayın. **Ajan ekle** o konuşmanın kopyasından grup kurar. **Grup Ajan** menüsünden yeni veya mevcut bir sohbet seçebilirsiniz.
- Platform sayfasında Shrimp sohbetleri, bu Mac’teki Claude Code ve Codex oturumları ve içe aktarılan web geçmişi ayrı listelenir. **Sürdür** veya **Grup kur** ile bir kopyadan devam edin. Yerel oturumlar bu macOS kullanıcısına aittir. Önceki hesaplardan kayıtlar içerebilir. Grup kurmadan önce paylaşılacak geçmişi kontrol edin.
- Yerel geçmiş Shrimp açılırken, tekrar etkin olduğunda (en az 60 saniye arayla) veya **Yenile** ile okunur. Claude Code için `~/.claude/projects`, Codex için `~/.codex/sessions` ve `~/.codex/archived_sessions` taranır. Codex'in sıkıştırılmış kayıtları için zstd gerekir. Yerel dosya biçimleri istemci sürümüne göre değişebilir. Araç çıktıları ve ara işlem kayıtları sohbet metnine katılmaz.
- Bulut geçmişi varsayılan tarayıcıda açılır. Oturum açmak web sohbetlerini eşitlemez. [ChatGPT](https://help.openai.com/en/articles/7260999-exporting-your-chatgpt-history-and-data) veya [Claude](https://support.claude.com/en/articles/9450526-export-your-claude-data) veri arşivini **Sohbet Arşivi** üzerinden ZIP veya conversations JSON olarak ekleyin. Açılmış JSON başına 150 MB, ZIP başına 500 MB sohbet verisi sınırı vardır. Tek bir konuşma için **Gruba aktar** alanına istediğiniz metni yapıştırabilirsiniz. ChatGPT’de etkin dal alınır. Ekler ve orijinal sohbetteki sonraki değişiklikler kopyaya taşınmaz.

## Grup Ajan

1. Ajanları, rollerini ve sıralarını seçin. Sohbetin altındaki **Modeller** düğmesiyle her ajan için bu sohbete özel model seçin veya kimliğini yazın. Değişiklik bir sonraki istekte uygulanır. Kullanılabilir modeller hesaba bağlıdır.
2. **Otomatik** modda tek bir görev gönderin. Yanıtlar sırayla paylaşılır. Her istekte görev, roller ve son yaklaşık 48.000 karakter sıradaki sağlayıcıya iletilir. Ajanlar aynı fikirde olsalar da **Durdur**, Esc veya dur yazıp Enter’a basana kadar devam eder. Uygulama açık olmalıdır. Elle aktarım, sağlayıcı hatası, bağlantı kopması, kota veya kullanıcı kararı gerektiğinde çalışma bekler.
3. Otomatik modda tur veya harcama sınırı yoktur. API ücretleri ve hesabınızdaki ücretli ek kullanım birikebilir. Sayıyı kısıtlamak için **Sabit tur** seçeneğinde 1–5 tur ayarlayın. **Devam et** bekleyen ajandan sürdürür. **Tartışmayı sürdür** tamamlanmış görevi tekrar yazmadan başlatır.
4. **Hesap → Ayarlar** altında önemli kararlar için soru sorma tercihi bulunur. Ajanın özel durum bildirimi sırayı durdurur. Öneriyi onaylayabilir, alternatif isteyebilir veya kararınızı yazabilirsiniz. Bildirimi tespit etmek modelin talimata uymasına bağlıdır. Ayar yalnızca metin tartışmasını etkiler. Ajanlara bilgisayarda işlem yetkisi vermez.
5. **Hesap → Kullanım** Codex’in plan pencerelerini [resmî app-server](https://developers.openai.com/codex/app-server/) üzerinden, Claude yüzdelerini ise Claude masaüstünün son yerel ölçümünden gösterir. Claude verisi eski veya farklı bir masaüstü hesabına ait olabilir. Ölçümün zamanını kontrol edin. API ve elle aktarım için kota yüzdesi varsayılmaz. Shrimp yanıt sayısı ayrı bir göstergedir.
6. **Dosya Gezgini** içinden İndirilenler’i açın, dosyayı sürükleyin veya Finder’da Shrimp ile açın. Önizleme biçimleri Quick Look desteğine bağlıdır. Bu dosyalar ajanlara otomatik gönderilmez.

Yerel konuşmalar, arşiv, sabitlenen sohbetlerin kimlikleri ve dosya yolları kullanıcının Application Support klasöründe JSON olarak saklanır. Ek uygulama şifrelemesi yoktur. Sağ tıklayarak yerel kaydı kaldırabilirsiniz. Diskteki özgün dosya, web sohbeti ve başka gruplara alınmış kopyalar silinmez.

