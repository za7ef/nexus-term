// صفحتا «سياسة الاستخدام» و«سياسة الخصوصية».
import SwiftUI

enum Policy {
    case terms, privacy

    var title: String {
        switch self {
        case .terms: return tr("Terms of Use", "سياسة الاستخدام")
        case .privacy: return tr("Privacy Policy", "سياسة الخصوصية")
        }
    }

    var updated: String { tr("Last updated: December 2, 2026", "آخر تحديث: 2 ديسمبر 2026") }

    var sections: [(String, String)] { AppSettings.shared.arabic ? arabicSections : englishSections }

    private var englishSections: [(String, String)] {
        switch self {
        case .terms:
            return [
                ("Definition", "Nexus Term is a free, open-source app that shows the device status in a sci-fi interface, with a built-in command terminal, an in-app browser, and a private file manager. The interface is inspired by eDEX-UI."),
                ("About the terminal", "The terminal is not a real system shell, because iOS does not allow apps to run system commands. The available commands are built into the app and work only inside its sandbox. The ping command measures response time with an HTTPS request, since ICMP is not available to apps."),
                ("Accuracy of readings", "CPU, RAM, storage, battery and network data are read from public iOS APIs and may differ from actual values or from other tools. The map location is approximate, based on the public IP, and may be far from the real location."),
                ("Browser and downloads", "All links open inside the in-app browser and are never handed to another app. Links that request external apps (such as phone, mail, or stores) are blocked. Downloads are saved in the Downloads folder inside the app. The user is responsible for the sites visited and the files downloaded, and for respecting their owners' rights."),
                ("File manager", "The file manager shows only the app's own files and cannot reach device files or other apps. Files deleted inside the app cannot be recovered."),
                ("Acceptable use", "The app must not be used for any activity that violates applicable laws, including downloading pirated content or accessing systems without permission."),
                ("Installation", "The app is installed outside the App Store with sideloading tools, and the signing validity depends on the tool used."),
                ("License", "The app's code is licensed under GPL-3.0, including the sound effects taken from eDEX-UI under the same license. Anyone may copy, modify and redistribute the code under the license terms."),
                ("Disclaimer", "The app is provided \"as is\" without any warranty. The developer is not liable for any damage from its use, including data loss or battery or cellular data usage."),
                ("Changes", "This policy may be updated with new releases. Continuing to use the app after an update means accepting it."),
            ]
        case .privacy:
            return [
                ("Summary", "The app collects no personal data, and has no accounts, ads, trackers, or usage analytics."),
                ("Data on the device", "Settings, app files and downloads are stored on the device only, inside the app sandbox, and are not sent anywhere. Deleting the app deletes all of it. The terminal history is not kept after the app closes."),
                ("Device readings", "CPU, RAM, storage, battery and network data are read on the device only to display them, and are neither stored nor sent."),
                ("Network connections", "The app connects to the internet only in these cases:\n• Checking for a newer release on GitHub.\n• Getting the public IP and its approximate location (city and coordinates) for the map, through ipwho.is, or ipapi.co as a fallback. This can be turned off in Settings with \"Show location on map\".\n• The ip command requests the public IP from ipify.\n• The ping, curl and nslookup commands connect only to addresses the user types.\nThese services have their own privacy policies, and the app sends them nothing about the user beyond what any network request carries automatically, such as the public IP."),
                ("In-app browser", "Sites visited in the in-app browser handle data under their own policies. Cookies and site data are stored only inside the app, and open tab links are saved to restore them on next launch. The default search engine is DuckDuckGo."),
                ("Importing files", "Files can be imported into the app from the Files app or from Photos. Imported files are copied into the app and nothing is ever exported or shared out of it. The Photos picker is provided by iOS and gives the app only the items selected, without access to the photo library."),
                ("AI models", "By default, AI chat uses Apple's on-device model (Apple Intelligence): questions and answers are processed on the device without internet and are not sent to any server. If an API provider is selected in Settings (Google Gemini, OpenAI, or an OpenAI-compatible URL), the chat messages and the conversation context are sent to that provider over HTTPS and are subject to its own privacy policy and terms. The API key is stored only in the device Keychain, is sent only to the selected provider, and is never logged. If the provider fails, the reason is shown and no other model is used. The chat window history is saved on the device only and is cleared with \"New chat\"."),
                ("Media player", "Audio and video files play inside the app only. Playback info (file name) is shown on the lock screen controls while playing."),
                ("Permissions", "The app does not request location, photo library, camera, microphone, or contacts permission."),
                ("Changes", "This policy may be updated with new releases, and the last update date appears at the top of the page."),
            ]
        }
    }

    private var arabicSections: [(String, String)] {
        switch self {
        case .terms:
            return [
                ("التعريف", "Nexus Term تطبيق مجاني ومفتوح المصدر يعرض حالة الجهاز بواجهة بأسلوب الخيال العلمي، ويضم طرفية بأوامر مدمجة ومتصفحًا داخليًا ومدير ملفات خاصًا بالتطبيق. الواجهة مستوحاة من مشروع eDEX-UI."),
                ("طبيعة الطرفية", "الطرفية في التطبيق ليست طرفية نظام حقيقية، إذ لا يسمح نظام iOS للتطبيقات بتشغيل أوامر النظام. الأوامر المتاحة مدمجة في التطبيق وتعمل داخل حاويته فقط. والأمر ping يقيس زمن الاستجابة بطلب HTTPS لأن حزم ICMP غير متاحة للتطبيقات."),
                ("دقة القراءات", "تُقرأ بيانات المعالج والذاكرة والتخزين والبطارية والشبكة من واجهات iOS العامة، وقد تختلف عن القيم الفعلية أو عن ما تعرضه أدوات أخرى. والموقع على الخريطة تقريبي ومبني على العنوان العام، وقد يكون بعيدًا عن الموقع الحقيقي."),
                ("المتصفح والتنزيلات", "تُفتح كل الروابط داخل المتصفح الداخلي، ولا تُحوَّل إلى أي تطبيق آخر. والروابط التي تطلب تطبيقات خارجية (مثل الهاتف والبريد والمتاجر) تُحظر. وتُحفظ التنزيلات في مجلد Downloads داخل التطبيق. يتحمّل المستخدم مسؤولية المواقع التي يزورها والملفات التي ينزّلها، والتزامه بحقوق أصحابها."),
                ("مدير الملفات", "يعرض مدير الملفات ملفات التطبيق فقط، ولا يصل إلى ملفات الجهاز أو التطبيقات الأخرى. الملفات المحذوفة من داخل التطبيق لا يمكن استرجاعها."),
                ("الاستخدام المقبول", "يُمنع استخدام التطبيق في أي نشاط مخالف للأنظمة والقوانين المعمول بها، ومن ذلك تنزيل محتوى منسوخ بطريقة غير مشروعة أو الوصول إلى أنظمة دون إذن."),
                ("التثبيت", "يُثبَّت التطبيق خارج متجر التطبيقات بأدوات التثبيت الجانبي، وتخضع مدة صلاحية التوقيع لأداة التثبيت المستخدمة."),
                ("الترخيص", "شيفرة التطبيق مرخّصة بـ GPL-3.0، وتشمل المؤثرات الصوتية المأخوذة من مشروع eDEX-UI بالرخصة نفسها. ويحق لأي أحد نسخ الشيفرة وتعديلها وإعادة توزيعها وفق شروط الرخصة."),
                ("إخلاء المسؤولية", "يُقدَّم التطبيق «كما هو» دون أي ضمان، ولا يتحمّل المطوّر أي ضرر ينتج عن استخدامه، بما في ذلك فقدان البيانات أو استهلاك البطارية أو البيانات الخلوية."),
                ("التعديلات", "قد تُحدَّث هذه السياسة مع الإصدارات الجديدة، ويُعدّ الاستمرار في استخدام التطبيق بعد التحديث قبولًا بها."),
            ]
        case .privacy:
            return [
                ("ملخص", "لا يجمع التطبيق أي بيانات شخصية، ولا يحتوي على حسابات أو إعلانات أو أدوات تتبّع أو إحصائيات استخدام."),
                ("البيانات على الجهاز", "تُحفظ الإعدادات وملفات التطبيق والتنزيلات على الجهاز فقط، داخل حاوية التطبيق، ولا تُرسل إلى أي جهة. ويُحذف كل ذلك بحذف التطبيق. وسجل الطرفية لا يُحفظ بعد إغلاق التطبيق."),
                ("قراءات الجهاز", "تُقرأ بيانات المعالج والذاكرة والتخزين والبطارية والشبكة على الجهاز لعرضها فقط، ولا تُحفظ ولا تُرسل."),
                ("الاتصالات الشبكية", "يتصل التطبيق بالإنترنت في الحالات التالية فقط:\n• التحقق من وجود إصدار أحدث عبر GitHub.\n• معرفة العنوان العام وموقعه التقريبي (المدينة والإحداثيات) لعرضه على الخريطة، عبر خدمة ipwho.is، أو ipapi.co عند تعذّرها. يمكن إيقاف ذلك من الإعدادات عبر «إظهار الموقع على الخريطة».\n• الأمر ip يطلب العنوان العام من خدمة ipify.\n• الأوامر ping وcurl وnslookup تتصل بالعناوين التي يكتبها المستخدم فقط.\nتخضع هذه الخدمات لسياسات الخصوصية الخاصة بها، ولا يُرسل لها التطبيق أي معلومات عن المستخدم غير ما يصل تلقائيًا مع أي طلب شبكي، مثل العنوان العام."),
                ("المتصفح الداخلي", "المواقع التي تُزار في المتصفح الداخلي تتعامل مع البيانات وفق سياساتها الخاصة. تُحفظ ملفات تعريف الارتباط وبيانات المواقع داخل التطبيق فقط، وتُحفظ روابط التبويبات المفتوحة لاستعادتها عند التشغيل التالي. ومحرك البحث الافتراضي DuckDuckGo."),
                ("استيراد الملفات", "يمكن استيراد الملفات إلى التطبيق من تطبيق الملفات أو من الصور. تُنسخ الملفات المستوردة إلى داخل التطبيق، ولا يُصدَّر أو يُشارَك أي شيء إلى خارجه. منتقي الصور من iOS نفسه، ويعطي التطبيق العناصر المختارة فقط دون الوصول إلى مكتبة الصور."),
                ("نماذج الذكاء الاصطناعي", "افتراضيًا تستخدم محادثة الذكاء الاصطناعي نموذج أبل على الجهاز (Apple Intelligence)، فتُعالَج الأسئلة والردود على الجهاز دون إنترنت ولا تُرسل لأي خادم. وعند اختيار مزود عبر مفتاح API في الإعدادات (Google Gemini أو OpenAI أو رابط متوافق مع OpenAI)، تُرسل رسائل المحادثة وسياقها إلى ذلك المزود عبر HTTPS، وتخضع لسياسة خصوصيته وشروطه. ويُحفظ مفتاح API في Keychain على الجهاز فقط، ولا يُرسل إلا للمزود المختار، ولا يُكتب في أي سجل. وعند فشل المزود يظهر السبب ولا يُستخدم أي نموذج آخر. وسجل نافذة المحادثة محفوظ على الجهاز فقط ويُمسح بزر «محادثة جديدة»."),
                ("مشغل الوسائط", "ملفات الصوت والفيديو تُشغَّل داخل التطبيق فقط. يظهر اسم الملف في أزرار التحكم على شاشة القفل أثناء التشغيل."),
                ("الصلاحيات", "لا يطلب التطبيق صلاحية الموقع أو مكتبة الصور أو الكاميرا أو الميكروفون أو جهات الاتصال."),
                ("التعديلات", "قد تُحدَّث هذه السياسة مع الإصدارات الجديدة، ويظهر تاريخ آخر تحديث أعلى الصفحة."),
            ]
        }
    }
}

struct PolicyView: View {
    let policy: Policy
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        let t = settings.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(policy.updated).font(Mono.font(10)).foregroundStyle(t.accent.opacity(0.6))
                ForEach(Array(policy.sections.enumerated()), id: \.offset) { item in
                    HUDSection(title: item.element.0) {
                        Text(item.element.1).font(Mono.font(12)).foregroundStyle(t.accent.opacity(0.9))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(14)
        }
        .hudScreen(policy.title, .back)
    }
}
