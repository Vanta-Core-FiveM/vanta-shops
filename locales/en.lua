local Translations = {
    info = {
        open_shop = 'Open Shop',
    },
    error = {
        missing_license = 'Missing a %{value} license for this product',
        too_far = 'You are too far from the shop',
        not_allowed = 'This shop isn\'t open to you',
        off_duty = 'You need to be on duty',
        product_job = 'You can\'t buy this here',
        out_of_stock = 'Not enough in stock',
    },
}

Lang = Lang or Locale:new({
    phrases = Translations,
    warnOnMissing = true
})
