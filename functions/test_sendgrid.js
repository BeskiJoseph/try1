
const sgMail = require('@sendgrid/mail');

// User provided API key
const API_KEY = 'YOUR_SENDGRID_API_KEY';

sgMail.setApiKey(API_KEY);

const msg = {
    to: 'beskiaz095@gmail.com',
    from: 'beskijosphjr@gmail.com', // Verified sender identified from user input
    // Ideally user should provide a verified sender email. If not, this might fail.
    // But often SendGrid allows testing with single sender verification. 
    // I'll try a generic one or maybe 'test@example.com' if user hasn't verified a domain.
    // Actually, SendGrid requires a verified sender identity. I will use the user's email as from if they verified it, 
    // or just try and see the error. 
    // Common workaround for quick test: use the same email as to and from if they verified it as a specific sender.
    subject: 'Sending with SendGrid is Fun',
    text: 'and easy to do anywhere, even with Node.js',
    html: '<strong>and easy to do anywhere, even with Node.js</strong>',
};

async function sendTest() {
    try {
        console.log('Sending email...');
        await sgMail.send(msg);
        console.log('Email sent successfully');
    } catch (error) {
        console.error(error);
        if (error.response) {
            console.error(error.response.body);
        }
    }
}

sendTest();
