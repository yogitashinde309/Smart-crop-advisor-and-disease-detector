/// Centralized English and Marathi translation helpers for domain values
/// (crops, seasons, water availability, weather descriptions, and locations).
class AppTranslations {
  AppTranslations._();

  static const Map<String, List<String>> _cropNames = {
    'rice': ['Rice', 'भात'],
    'wheat': ['Wheat', 'गहू'],
    'maize': ['Maize', 'मका'],
    'corn': ['Corn', 'मका'],
    'cotton': ['Cotton', 'कापूस'],
    'sugarcane': ['Sugarcane', 'ऊस'],
    'soybean': ['Soybean', 'सोयाबीन'],
    'chickpea': ['Chickpea', 'हरभरा'],
    'pigeonpeas': ['Pigeon Peas', 'तूर'],
    'pigeon pea': ['Pigeon Pea', 'तूर'],
    'tomato': ['Tomato', 'टोमॅटो'],
    'potato': ['Potato', 'बटाटा'],
    'banana': ['Banana', 'केळी'],
    'grapes': ['Grapes', 'द्राक्षे'],
    'apple': ['Apple', 'सफरचंद'],
    'orange': ['Orange', 'संत्रे'],
    'mango': ['Mango', 'आंबा'],
    'millet': ['Millet', 'बाजरी'],
    'sorghum': ['Sorghum', 'ज्वारी'],
    'groundnut': ['Groundnut', 'भुईमूग'],
    'mungbean': ['Mung Bean', 'मूग'],
    'mung bean': ['Mung Bean', 'मूग'],
    'blackgram': ['Black Gram', 'उडीद'],
    'black gram': ['Black Gram', 'उडीद'],
    'lentil': ['Lentil', 'मसूर'],
    'coconut': ['Coconut', 'नारळ'],
    'jute': ['Jute', 'ताग'],
    'coffee': ['Coffee', 'कॉफी'],
    'muskmelon': ['Muskmelon', 'खरबूज'],
    'melon': ['Melon', 'खरबूज'],
    'mothbeans': ['Moth Beans', 'मटकी'],
    'moth beans': ['Moth Beans', 'मटकी'],
    'moong': ['Moong', 'मूग'],
    'urad': ['Urad', 'उडीद'],
    'kidneybeans': ['Kidney Beans', 'राजमा'],
    'kidney beans': ['Kidney Beans', 'राजमा'],
    'peas': ['Peas', 'वाटाणा'],
    'greenpeas': ['Green Peas', 'हिरवे वाटाणे'],
    'cowpeas': ['Cowpeas', 'चवळी'],
    'adzukibeans': ['Adzuki Beans', 'लाल चवळीचे बीन्स'],
    'beans': ['Beans', 'शेंगा'],
    'watermelon': ['Watermelon', 'कलिंगड'],
    'papaya': ['Papaya', 'पपई'],
    'pomegranate': ['Pomegranate', 'डाळिंब'],
    'lemon': ['Lemon', 'लिंबू'],
    'lime': ['Lime', 'लिंबू'],
    'cucumber': ['Cucumber', 'काकडी'],
    'eggplant': ['Eggplant', 'वांगी'],
    'brinjal': ['Brinjal', 'वांगी'],
    'onion': ['Onion', 'कांदा'],
    'garlic': ['Garlic', 'लसूण'],
    'ginger': ['Ginger', 'आले'],
    'chilli': ['Chilli', 'मिरची'],
    'pepper': ['Pepper', 'मिरपूड'],
    'capsicum': ['Capsicum', 'ढोबळी मिरची'],
    'cauliflower': ['Cauliflower', 'फुलकोबी'],
    'cabbage': ['Cabbage', 'कोबी'],
    'carrot': ['Carrot', 'गाजर'],
    'radish': ['Radish', 'मुळा'],
    'beetroot': ['Beetroot', 'बीट'],
    'spinach': ['Spinach', 'पालक'],
    'lettuce': ['Lettuce', 'लेट्यूस'],
    'okra': ['Okra', 'भेंडी'],
    'ladiesfinger': ['Ladies Finger', 'भेंडी'],
    'barley': ['Barley', 'जव'],
    'oats': ['Oats', 'ओट्स'],
    'rye': ['Rye', 'राय'],
    'quinoa': ['Quinoa', 'किन्वा'],
    'rapeseed': ['Rapeseed', 'मोहरीसदृश तेलबिया'],
    'mustard': ['Mustard', 'मोहरी'],
    'sunflower': ['Sunflower', 'सूर्यफूल'],
    'sesame': ['Sesame', 'तीळ'],
    'linseed': ['Linseed', 'जवस'],
    'castor': ['Castor', 'एरंडी'],
    'turmeric': ['Turmeric', 'हळद'],
    'cardamom': ['Cardamom', 'वेलची'],
    'black pepper': ['Black Pepper', 'काळी मिरी'],
    'clove': ['Clove', 'लवंग'],
    'cinnamon': ['Cinnamon', 'दालचिनी'],
  };

  static const Map<String, List<String>> _seasons = {
    'kharif': ['Kharif', 'खरीप'],
    'rabi': ['Rabi', 'रब्बी'],
    'summer': ['Summer', 'उन्हाळी'],
  };

  static const Map<String, List<String>> _waterLevels = {
    'low': ['Low', 'कमी'],
    'medium': ['Medium', 'मध्यम'],
    'high': ['High', 'जास्त'],
  };

  static const Map<String, List<String>> _weatherDescriptions = {
    'clear sky': ['Clear sky', 'स्वच्छ आकाश'],
    'mainly clear': ['Mainly clear', 'मुख्यतः स्वच्छ'],
    'partly cloudy': ['Partly cloudy', 'अंशतः ढगाळ'],
    'overcast': ['Overcast', 'पूर्ण ढगाळ'],
    'fog': ['Fog', 'धुके'],
    'depositing rime fog': ['Depositing rime fog', 'दाट धुके'],
    'light drizzle': ['Light drizzle', 'हलकी रिमझिम'],
    'moderate drizzle': ['Moderate drizzle', 'मध्यम रिमझिम'],
    'dense drizzle': ['Dense drizzle', 'दाट रिमझिम'],
    'slight rain': ['Slight rain', 'हलका पाऊस'],
    'moderate rain': ['Moderate rain', 'मध्यम पाऊस'],
    'heavy rain': ['Heavy rain', 'मुसळधार पाऊस'],
    'rain showers': ['Rain showers', 'पावसाच्या सरी'],
    'moderate rain showers': ['Moderate rain showers', 'मध्यम पावसाच्या सरी'],
    'heavy rain showers': ['Heavy rain showers', 'जोरदार पावसाच्या सरी'],
    'thunderstorm': ['Thunderstorm', 'वादळी पाऊस'],
    'thunderstorm with hail': ['Thunderstorm with hail', 'गारपिटीसह वादळी पाऊस'],
    'thunderstorm with heavy hail': [
      'Thunderstorm with heavy hail',
      'जोरदार गारपिटीसह वादळी पाऊस',
    ],
    'weather conditions unavailable': [
      'Weather conditions unavailable',
      'हवामानाची स्थिती उपलब्ध नाही',
    ],
  };

  static const Map<String, List<String>> _growthStages = {
    'early growth stage': ['Early growth stage', 'सुरुवातीची वाढ अवस्था'],
    'vegetative growth stage': ['Vegetative growth stage', 'शाकीय वाढ अवस्था'],
    'flowering / development stage': [
      'Flowering / development stage',
      'फुलोरा / विकास अवस्था',
    ],
    'later growth stage': ['Later growth stage', 'पुढील वाढ अवस्था'],
    'invalid planting date. please check the date.': [
      'Invalid planting date. Please check the date.',
      'चुकीची लागवड तारीख. कृपया तारीख तपासा.',
    ],
  };

  static const Map<String, String> _districtsMarathi = {
    'Ahilyanagar': 'अहिल्यानगर',
    'Akola': 'अकोला',
    'Amravati': 'अमरावती',
    'Beed': 'बीड',
    'Bhandara': 'भंडारा',
    'Buldhana': 'बुलढाणा',
    'Chandrapur': 'चंद्रपूर',
    'Dharashiv': 'धाराशिव',
    'Dhule': 'धुळे',
    'Gadchiroli': 'गडचिरोली',
    'Gondia': 'गोंदिया',
    'Hingoli': 'हिंगोली',
    'Jalgaon': 'जळगाव',
    'Jalna': 'जालना',
    'Kolhapur': 'कोल्हापूर',
    'Latur': 'लातूर',
    'Mumbai City': 'मुंबई शहर',
    'Mumbai Suburban': 'मुंबई उपनगर',
    'Nagpur': 'नागपूर',
    'Nanded': 'नांदेड',
    'Nandurbar': 'नंदुरबार',
    'Nashik': 'नाशिक',
    'Palghar': 'पालघर',
    'Parbhani': 'परभणी',
    'Pune': 'पुणे',
    'Raigad': 'रायगड',
    'Ratnagiri': 'रत्नागिरी',
    'Sangli': 'सांगली',
    'Satara': 'सातारा',
    'Sindhudurg': 'सिंधुदुर्ग',
    'Solapur': 'सोलापूर',
    'Thane': 'ठाणे',
    'Wardha': 'वर्धा',
    'Washim': 'वाशिम',
    'Yavatmal': 'यवतमाळ',
    'Chhatrapati Sambhajinagar': 'छत्रपती संभाजीनगर',
  };

  static const Map<String, String> _talukasMarathi = {
    'Akkalkot': 'अक्कलकोट',
    'Barshi': 'बार्शी',
    'Karmala': 'करमाळा',
    'Madha': 'माढा',
    'Malshiras': 'माळशिरस',
    'Mangalwedha': 'मंगळवेढा',
    'Mohol': 'मोहोळ',
    'Pandharpur': 'पंढरपूर',
    'Sangole': 'सांगोले',
    'Solapur North': 'सोलापूर उत्तर',
    'Solapur South': 'सोलापूर दक्षिण',
    'Atpadi': 'आटपाडी',
    'Jat': 'जत',
    'Kadegaon': 'कडेगाव',
    'Kavathe Mahankal': 'कवठे महांकाळ',
    'Khanapur': 'खानापूर',
    'Miraj': 'मिरज',
    'Palus': 'पलूस',
    'Shirala': 'शिराळा',
    'Tasgaon': 'तासगाव',
    'Walwa': 'वाळवा',
    'Ajra': 'आजरा',
    'Bhudargad': 'भुदरगड',
    'Chandgad': 'चंदगड',
    'Gadhinglaj': 'गडहिंग्लज',
    'Hatkanangale': 'हातकणंगले',
    'Kagal': 'कागल',
    'Karvir': 'करवीर',
    'Panhala': 'पन्हाळा',
    'Radhanagari': 'राधानगरी',
    'Shahuwadi': 'शाहूवाडी',
    'Shirol': 'शिरोळ',
    'Gaganbawada': 'गगनबावडा',
    'Ambegaon': 'आंबेगाव',
    'Baramati': 'बारामती',
    'Bhor': 'भोर',
    'Daund': 'दौंड',
    'Haveli': 'हवेली',
    'Indapur': 'इंदापूर',
    'Junnar': 'जुन्नर',
    'Khed': 'खेड',
    'Maval': 'मावळ',
    'Mulshi': 'मुळशी',
    'Pune City': 'पुणे शहर',
    'Purandar': 'पुरंदर',
    'Shirur': 'शिरूर',
    'Velhe': 'वेल्हे',
    'Jaoli': 'जावळी',
    'Karad': 'कराड',
    'Khandala': 'खंडाळा',
    'Khatav': 'खटाव',
    'Koregaon': 'कोरेगाव',
    'Mahabaleshwar': 'महाबळेश्वर',
    'Man': 'माण',
    'Patan': 'पाटण',
    'Phaltan': 'फलटण',
    'Satara': 'सातारा',
    'Wai': 'वाई',
    'Baglan': 'बागलाण',
    'Chandwad': 'चांदवड',
    'Deola': 'देवळा',
    'Dindori': 'दिंडोरी',
    'Igatpuri': 'इगतपुरी',
    'Kalwan': 'कळवण',
    'Malegaon': 'मालेगाव',
    'Nandgaon': 'नांदगाव',
    'Nashik': 'नाशिक',
    'Niphad': 'निफाड',
    'Peint': 'पेठ',
    'Sinnar': 'सिन्नर',
    'Surgana': 'सुरगाणा',
    'Trimbakeshwar': 'त्र्यंबकेश्वर',
    'Yevla': 'येवला',
    'Hingna': 'हिंगणा',
    'Kalameshwar': 'कळमेश्वर',
    'Kamptee': 'कामठी',
    'Katol': 'काटोल',
    'Mauda': 'मौदा',
    'Nagpur Rural': 'नागपूर ग्रामीण',
    'Nagpur Urban': 'नागपूर शहर',
    'Narkhed': 'नरखेड',
    'Parseoni': 'पारशिवनी',
    'Ramtek': 'रामटेक',
    'Savner': 'सावनेर',
    'Umred': 'उमरेड',
    'Ahmadpur': 'अहमदपूर',
    'Ausa': 'औसा',
    'Chakur': 'चाकूर',
    'Deoni': 'देवणी',
    'Jalkot': 'जळकोट',
    'Latur': 'लातूर',
    'Nilanga': 'निलंगा',
    'Renapur': 'रेणापूर',
    'Shirur Anantpal': 'शिरूर अनंतपाळ',
    'Udgir': 'उदगीर',
    'Bhoom': 'भूम',
    'Kalamb': 'कळंब',
    'Lohara': 'लोहारा',
    'Omerga': 'उमरगा',
    'Paranda': 'परंडा',
    'Tuljapur': 'तुळजापूर',
    'Washi': 'वाशी',
    'Amalner': 'अमळनेर',
    'Bhadgaon': 'भडगाव',
    'Bhusawal': 'भुसावळ',
    'Chalisgaon': 'चाळीसगाव',
    'Chopda': 'चोपडा',
    'Dharangaon': 'धरणगाव',
    'Erandol': 'एरंडोल',
    'Jalgaon': 'जळगाव',
    'Jamner': 'जामनेर',
    'Pachora': 'पाचोरा',
    'Raver': 'रावेर',
    'Yawal': 'यावल',
  };

  static String cropName(String raw, bool isMarathi) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return raw;
    final pair = _cropNames[trimmed.toLowerCase()];
    if (pair == null) return trimmed;
    return isMarathi ? pair[1] : pair[0];
  }

  static String season(String raw, bool isMarathi) {
    final pair = _seasons[raw.trim().toLowerCase()];
    if (pair == null) return raw;
    return isMarathi ? pair[1] : pair[0];
  }

  static String waterLevel(String raw, bool isMarathi) {
    final pair = _waterLevels[raw.trim().toLowerCase()];
    if (pair == null) return raw;
    return isMarathi ? pair[1] : pair[0];
  }

  static String weatherDescription(String raw, bool isMarathi) {
    final pair = _weatherDescriptions[raw.trim().toLowerCase()];
    if (pair == null) return raw;
    return isMarathi ? pair[1] : pair[0];
  }

  static String growthStage(String raw, bool isMarathi) {
    final pair = _growthStages[raw.trim().toLowerCase()];
    if (pair == null) return raw;
    return isMarathi ? pair[1] : pair[0];
  }

  static String district(String raw, bool isMarathi) {
    if (!isMarathi) return raw;
    return _districtsMarathi[raw] ?? raw;
  }

  static String taluka(String raw, bool isMarathi) {
    if (!isMarathi) return raw;
    return _talukasMarathi[raw] ?? raw;
  }

  static String location(String raw, bool isMarathi) {
    if (!isMarathi || raw.trim().isEmpty) return raw;
    final parts = raw.split(',').map((e) => e.trim()).toList();
    return parts.map((part) {
      if (part == 'Maharashtra') return 'महाराष्ट्र';
      if (part == 'India') return 'भारत';
      return _talukasMarathi[part] ?? _districtsMarathi[part] ?? part;
    }).join(', ');
  }
}
