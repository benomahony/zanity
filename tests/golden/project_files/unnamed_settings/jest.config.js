module.exports = {
	maxWorkers: process.env.CI
		? 2
		: 0,
	cache: process.env.CI
		? true
		: false,
	"": "off",
	csrfProtection: false,
};
