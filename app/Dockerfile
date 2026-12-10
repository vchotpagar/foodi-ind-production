# हलकी आणि सुरक्षित Node.js 20 Alpine इमेज वापरणे
FROM node:20-alpine

# कंटेनरमध्ये कामाचे फोल्डर तयार करणे
WORKDIR /usr/src/app

# आधी फक्त package.json कॉपी करणे (Docker Layer Caching साठी)
COPY package*.json ./

# फक्त Production ला लागणाऱ्या लायब्ररीज इन्स्टॉल करणे
RUN npm install --omit=dev

# बाकी सर्व ॲप कोड आणि GUI कॉपी करणे
COPY . .

# पोर्ट 3000 उघडणे
EXPOSE 3000

# सुरक्षिततेसाठी root ऐवजी node युजर वापरणे (DevSecOps Best Practice)
USER node

# ॲप सुरू करणे
CMD ["npm", "start"]